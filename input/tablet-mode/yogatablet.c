/*
 * yogatablet - tablet mode for the ThinkPad X13 Yoga Gen 2.
 *
 * The embedded controller only tracks the hinge once the host has completed
 * the reset handshake with the Intel Integrated Sensor Hub. This driver does
 * that handshake (polled, no interrupts, no DMA buffers), then reads the
 * posture from the ThinkPad HKEY.GMMS method and reports SW_TABLET_MODE.
 *
 * /dev/ish0 (root only, one user at a time) passes sensor hub messages to and
 * from a program, which does everything else: each write is one ISHTP packet
 * with its 4-byte header, each read returns one. Opening it restarts the
 * conversation with the firmware; after a suspend reads fail with EIO and the
 * program has to open it again.
 * Register layout as used by the Linux intel-ish-hid driver.
 */
#include <sys/param.h>
#include <sys/systm.h>
#include <sys/bus.h>
#include <sys/conf.h>
#include <sys/fcntl.h>
#include <sys/kernel.h>
#include <sys/lock.h>
#include <sys/malloc.h>
#include <sys/module.h>
#include <sys/priority.h>
#include <sys/mutex.h>
#include <sys/rman.h>
#include <sys/sysctl.h>
#include <sys/taskqueue.h>
#include <sys/uio.h>

#include <machine/bus.h>
#include <machine/resource.h>

#include <dev/pci/pcireg.h>
#include <dev/pci/pcivar.h>

#include <contrib/dev/acpica/include/acpi.h>
#include <dev/acpica/acpivar.h>
#include <dev/evdev/input.h>
#include <dev/evdev/evdev.h>

#define	ISH_PIMR		0x08
#define	ISH_FWSTS		0x34
#define	ISH_HOST_COMM		0x38
#define	ISH_HOST2ISH_DRBL	0x48
#define	ISH_ISH2HOST_DRBL	0x54
#define	ISH_ISH2HOST_MSG	0x60
#define	ISH_HOST2ISH_MSG	0xe0
#define	ISH_RMP2		0x368

#define	DRBL_BUSY		(1u << 31)
#define	HOST_READY		(1u << 7)
#define	PIMR_INT_EN		(1u << 0)
#define	PIMR_BUSYCLEAR		(1u << 8)

#define	PROTO_ISHTP		1
#define	PROTO_MNG		3
#define	MNG_RESET_NOTIFY	3
#define	MNG_RESET_NOTIFY_ACK	4

#define	MSG_MAX			128	/* size of the message registers */
#define	RING			32

struct ishmsg {
	uint32_t	len;
	uint32_t	data[MSG_MAX / 4];
};

struct yogatablet_softc {
	device_t	dev;
	struct resource	*mem;
	int		rid;
	struct mtx	mtx;
	struct taskqueue *tq;
	struct timeout_task task;
	struct evdev_dev *evdev;
	ACPI_HANDLE	hkey;
	int		messages;
	int		posture_ticks;	/* when it was last read */
	struct cdev	*cdev;
	bool		open;
	bool		stale;		/* suspended since it was opened */
	bool		dying;
	u_int		head, count;
	struct ishmsg	ring[RING];
	int		posture;	/* GMMS low byte */
	int		tablet;
};

#define	RD(sc, r)	bus_read_4((sc)->mem, (r))
#define	WR(sc, r, v)	bus_write_4((sc)->mem, (r), (v))

static void
yogatablet_send(struct yogatablet_softc *sc, uint32_t cmd, uint32_t payload)
{
	int i;

	/* Wait at most 100 ms for the firmware to take the previous message. */
	for (i = 0; i < 1000 && (RD(sc, ISH_HOST2ISH_DRBL) & DRBL_BUSY); i++)
		DELAY(100);
	if (i == 1000) {
		device_printf(sc->dev, "firmware busy, command %u dropped\n",
		    cmd);
		return;
	}
	WR(sc, ISH_HOST2ISH_MSG, payload);
	WR(sc, ISH_HOST2ISH_DRBL,
	    DRBL_BUSY | (cmd << 16) | (PROTO_MNG << 10) | sizeof(payload));
	(void)RD(sc, ISH_FWSTS);
}

/* Take one message from the firmware.  Returns false if there was none. */
static bool
yogatablet_service(struct yogatablet_softc *sc)
{
	struct ishmsg *m;
	uint32_t db, cmd, proto, len, data;
	u_int i;

	mtx_assert(&sc->mtx, MA_OWNED);
	db = RD(sc, ISH_ISH2HOST_DRBL);
	if (db == 0xffffffff || (db & DRBL_BUSY) == 0)
		return (false);
	proto = (db >> 10) & 0xf;
	cmd = (db >> 16) & 0xf;
	len = db & 0x3ff;
	if (proto == PROTO_ISHTP && sc->open && !sc->stale) {
		if (sc->count == RING)
			return (false);	/* the firmware waits for us */
		if (len >= 4 && len <= MSG_MAX) {
			m = &sc->ring[(sc->head + sc->count) % RING];
			m->len = len;
			for (i = 0; i < howmany(len, 4); i++)
				m->data[i] = RD(sc, ISH_ISH2HOST_MSG + i * 4);
			sc->count++;
			wakeup(&sc->ring);
		}
	} else if (proto == PROTO_MNG) {
		data = RD(sc, ISH_ISH2HOST_MSG);
		if (sc->messages++ < 20)
			device_printf(sc->dev,
			    "from firmware: doorbell %#x data %#x fwsts %#x\n",
			    db, data, RD(sc, ISH_FWSTS));
		if (cmd == MNG_RESET_NOTIFY) {
			WR(sc, ISH_HOST_COMM,
			    RD(sc, ISH_HOST_COMM) | HOST_READY);
			yogatablet_send(sc, MNG_RESET_NOTIFY_ACK, data & 0xffff);
		}
	}
	WR(sc, ISH_ISH2HOST_DRBL, 0);
	(void)RD(sc, ISH_FWSTS);
	return (true);
}

static void
yogatablet_handshake(struct yogatablet_softc *sc)
{
	mtx_assert(&sc->mtx, MA_OWNED);
	/* We poll, so keep the host interrupt off. */
	WR(sc, ISH_PIMR, RD(sc, ISH_PIMR) & ~(PIMR_INT_EN | PIMR_BUSYCLEAR));
	WR(sc, ISH_HOST_COMM, RD(sc, ISH_HOST_COMM) | HOST_READY);
	WR(sc, ISH_RMP2, 1);
	WR(sc, ISH_ISH2HOST_DRBL, 0);
	(void)RD(sc, ISH_FWSTS);
	yogatablet_send(sc, MNG_RESET_NOTIFY, 1);
}

/* Returns the GMMS posture code, or -1.  May sleep. */
static int
yogatablet_read_posture(struct yogatablet_softc *sc)
{
	ACPI_OBJECT arg, res;
	ACPI_OBJECT_LIST args = { 1, &arg };
	ACPI_BUFFER buf = { sizeof(res), &res };

	arg.Type = ACPI_TYPE_INTEGER;
	arg.Integer.Value = 0;
	if (ACPI_FAILURE(AcpiEvaluateObject(sc->hkey, "GMMS", &args, &buf)) ||
	    res.Type != ACPI_TYPE_INTEGER)
		return (-1);
	return (res.Integer.Value & 0xff);
}

static void
yogatablet_task(void *arg, int pending __unused)
{
	struct yogatablet_softc *sc = arg;
	int i, posture, tablet;
	bool open;

	mtx_lock(&sc->mtx);
	for (i = 0; i < 8 && yogatablet_service(sc); i++)
		;
	open = sc->open;
	mtx_unlock(&sc->mtx);

	if (ticks - sc->posture_ticks >= hz / 2) {
		sc->posture_ticks = ticks;
		posture = yogatablet_read_posture(sc);
		/* 1 laptop; 3 tablet; 4 and 5 stand or tent. */
		if (posture >= 1 && posture <= 5) {
			tablet = posture >= 3;
			mtx_lock(&sc->mtx);
			sc->posture = posture;
			if (tablet != sc->tablet) {
				sc->tablet = tablet;
				evdev_push_sw(sc->evdev, SW_TABLET_MODE, tablet);
				evdev_sync(sc->evdev);
			}
			mtx_unlock(&sc->mtx);
		}
	}
	/* The firmware is polled every 100 ms, or 10 ms while in use. */
	taskqueue_enqueue_timeout(sc->tq, &sc->task,
	    MAX(hz / (open ? 100 : 10), 1));
}

static int
ish_open(struct cdev *cdev, int flags, int type __unused, struct thread *td __unused)
{
	struct yogatablet_softc *sc = cdev->si_drv1;

	if ((flags & (FREAD | FWRITE)) != (FREAD | FWRITE))
		return (EINVAL);
	mtx_lock(&sc->mtx);
	if (sc->open || sc->dying) {
		mtx_unlock(&sc->mtx);
		return (EBUSY);
	}
	sc->open = true;
	sc->stale = false;
	sc->head = sc->count = 0;
	yogatablet_handshake(sc);	/* forget earlier conversations */
	mtx_unlock(&sc->mtx);
	return (0);
}

static int
ish_close(struct cdev *cdev, int flags __unused, int type __unused,
    struct thread *td __unused)
{
	struct yogatablet_softc *sc = cdev->si_drv1;

	mtx_lock(&sc->mtx);
	sc->open = false;
	sc->count = 0;
	if (!sc->dying)
		yogatablet_handshake(sc);	/* ends any sensor reporting */
	mtx_unlock(&sc->mtx);
	return (0);
}

/* One packet per read.  EAGAIN after a second without one. */
static int
ish_read(struct cdev *cdev, struct uio *uio, int flags __unused)
{
	struct yogatablet_softc *sc = cdev->si_drv1;
	struct ishmsg m;
	int error;

	mtx_lock(&sc->mtx);
	while (sc->count == 0) {
		if (sc->stale || sc->dying) {
			mtx_unlock(&sc->mtx);
			return (EIO);
		}
		error = mtx_sleep(&sc->ring, &sc->mtx, PCATCH, "ishrd", hz);
		if (error != 0 && sc->count == 0) {
			mtx_unlock(&sc->mtx);
			return (error == EWOULDBLOCK ? EAGAIN : error);
		}
	}
	m = sc->ring[sc->head];
	sc->head = (sc->head + 1) % RING;
	sc->count--;
	mtx_unlock(&sc->mtx);
	if (uio->uio_resid < m.len)
		return (EMSGSIZE);
	return (uiomove(m.data, m.len, uio));
}

static int
ish_write(struct cdev *cdev, struct uio *uio, int flags __unused)
{
	struct yogatablet_softc *sc = cdev->si_drv1;
	uint32_t data[MSG_MAX / 4];
	size_t len = uio->uio_resid;
	int error, i;

	if (len < 4 || len > MSG_MAX)
		return (EMSGSIZE);
	memset(data, 0, sizeof(data));
	error = uiomove(data, len, uio);
	if (error != 0)
		return (error);
	mtx_lock(&sc->mtx);
	for (i = 0; RD(sc, ISH_HOST2ISH_DRBL) & DRBL_BUSY; i++) {
		if (sc->stale || sc->dying || i == 200) {
			mtx_unlock(&sc->mtx);
			return (i == 200 ? EBUSY : EIO);
		}
		error = mtx_sleep(&sc->open, &sc->mtx, PCATCH, "ishwr",
		    MAX(hz / 200, 1));
		if (error != 0 && error != EWOULDBLOCK) {
			mtx_unlock(&sc->mtx);
			return (error == ERESTART ? EINTR : error);
		}
	}
	if (sc->stale || sc->dying) {
		mtx_unlock(&sc->mtx);
		return (EIO);
	}
	for (i = 0; i < howmany(len, 4); i++)
		WR(sc, ISH_HOST2ISH_MSG + i * 4, data[i]);
	WR(sc, ISH_HOST2ISH_DRBL, DRBL_BUSY | (PROTO_ISHTP << 10) | len);
	(void)RD(sc, ISH_FWSTS);
	mtx_unlock(&sc->mtx);
	return (0);
}

static struct cdevsw ish_cdevsw = {
	.d_version =	D_VERSION,
	.d_name =	"ish",
	.d_open =	ish_open,
	.d_close =	ish_close,
	.d_read =	ish_read,
	.d_write =	ish_write,
};

static int
yogatablet_probe(device_t dev)
{
	if (pci_get_vendor(dev) != 0x8086 || pci_get_device(dev) != 0xa0fc)
		return (ENXIO);
	device_set_desc(dev, "ThinkPad Yoga tablet mode (Intel ISH)");
	return (BUS_PROBE_DEFAULT);
}

static int
yogatablet_attach(device_t dev)
{
	struct yogatablet_softc *sc = device_get_softc(dev);
	struct sysctl_ctx_list *ctx;
	struct sysctl_oid_list *list;
	struct make_dev_args args;

	sc->dev = dev;
	sc->rid = PCIR_BAR(0);
	sc->mem = bus_alloc_resource_any(dev, SYS_RES_MEMORY, &sc->rid,
	    RF_ACTIVE);
	if (sc->mem == NULL) {
		device_printf(dev, "cannot map registers\n");
		return (ENXIO);
	}
	pci_enable_busmaster(dev);

	device_printf(dev, "before: fwsts %#x host_comm %#x pimr %#x\n",
	    RD(sc, ISH_FWSTS), RD(sc, ISH_HOST_COMM), RD(sc, ISH_PIMR));
	if (RD(sc, ISH_FWSTS) == 0xffffffff) {
		device_printf(dev, "device not responding\n");
		bus_release_resource(dev, SYS_RES_MEMORY, sc->rid, sc->mem);
		return (ENXIO);
	}

	if (ACPI_FAILURE(AcpiGetHandle(NULL, "\\_SB_.PC00.LPCB.EC__.HKEY",
	    &sc->hkey))) {
		device_printf(dev, "no ThinkPad HKEY object\n");
		bus_release_resource(dev, SYS_RES_MEMORY, sc->rid, sc->mem);
		return (ENXIO);
	}

	mtx_init(&sc->mtx, "yogatablet", NULL, MTX_DEF);

	sc->evdev = evdev_alloc();
	evdev_set_name(sc->evdev, "ThinkPad Yoga Tablet Mode Switch");
	evdev_set_phys(sc->evdev, device_get_nameunit(dev));
	evdev_set_id(sc->evdev, BUS_HOST, 0x17aa, 0, 1);
	evdev_support_event(sc->evdev, EV_SYN);
	evdev_support_event(sc->evdev, EV_SW);
	evdev_support_sw(sc->evdev, SW_TABLET_MODE);
	if (evdev_register_mtx(sc->evdev, &sc->mtx) != 0) {
		evdev_free(sc->evdev);
		mtx_destroy(&sc->mtx);
		bus_release_resource(dev, SYS_RES_MEMORY, sc->rid, sc->mem);
		return (ENXIO);
	}

	mtx_lock(&sc->mtx);
	yogatablet_handshake(sc);
	mtx_unlock(&sc->mtx);
	sc->posture_ticks = ticks;
	sc->tq = taskqueue_create("yogatablet", M_WAITOK,
	    taskqueue_thread_enqueue, &sc->tq);
	taskqueue_start_threads(&sc->tq, 1, PWAIT, "yogatablet");
	TIMEOUT_TASK_INIT(sc->tq, &sc->task, 0, yogatablet_task, sc);
	taskqueue_enqueue_timeout(sc->tq, &sc->task, 1);

	ctx = device_get_sysctl_ctx(dev);
	list = SYSCTL_CHILDREN(device_get_sysctl_tree(dev));
	SYSCTL_ADD_INT(ctx, list, OID_AUTO, "messages", CTLFLAG_RD,
	    &sc->messages, 0, "messages received from firmware");
	SYSCTL_ADD_INT(ctx, list, OID_AUTO, "posture", CTLFLAG_RD,
	    &sc->posture, 0, "1 laptop, 3 tablet, 4/5 stand or tent");
	SYSCTL_ADD_INT(ctx, list, OID_AUTO, "tablet", CTLFLAG_RD,
	    &sc->tablet, 0, "reported SW_TABLET_MODE");

	make_dev_args_init(&args);
	args.mda_flags = MAKEDEV_CHECKNAME | MAKEDEV_WAITOK;
	args.mda_devsw = &ish_cdevsw;
	args.mda_uid = UID_ROOT;
	args.mda_gid = GID_WHEEL;
	args.mda_mode = 0600;
	args.mda_si_drv1 = sc;
	/* Tablet mode works without it. */
	if (make_dev_s(&args, &sc->cdev, "ish%d", device_get_unit(dev)) != 0) {
		sc->cdev = NULL;
		device_printf(dev, "no device node, sensors unavailable\n");
	}
	return (0);
}

static int
yogatablet_detach(device_t dev)
{
	struct yogatablet_softc *sc = device_get_softc(dev);

	mtx_lock(&sc->mtx);
	if (sc->open) {
		mtx_unlock(&sc->mtx);
		return (EBUSY);
	}
	sc->dying = true;
	mtx_unlock(&sc->mtx);
	if (sc->cdev != NULL)
		destroy_dev(sc->cdev);
	while (taskqueue_cancel_timeout(sc->tq, &sc->task, NULL) != 0)
		taskqueue_drain_timeout(sc->tq, &sc->task);
	taskqueue_free(sc->tq);
	evdev_free(sc->evdev);
	device_printf(dev, "after: fwsts %#x, %d messages\n",
	    RD(sc, ISH_FWSTS), sc->messages);
	WR(sc, ISH_RMP2, 0);
	WR(sc, ISH_HOST_COMM, RD(sc, ISH_HOST_COMM) & ~HOST_READY);
	pci_disable_busmaster(dev);
	mtx_destroy(&sc->mtx);
	bus_release_resource(dev, SYS_RES_MEMORY, sc->rid, sc->mem);
	return (0);
}

static int
yogatablet_suspend(device_t dev)
{
	struct yogatablet_softc *sc = device_get_softc(dev);

	while (taskqueue_cancel_timeout(sc->tq, &sc->task, NULL) != 0)
		taskqueue_drain_timeout(sc->tq, &sc->task);
	mtx_lock(&sc->mtx);
	sc->stale = true;
	sc->count = 0;
	wakeup(&sc->ring);
	mtx_unlock(&sc->mtx);
	return (0);
}

static int
yogatablet_resume(device_t dev)
{
	struct yogatablet_softc *sc = device_get_softc(dev);

	mtx_lock(&sc->mtx);
	sc->messages = 0;
	yogatablet_handshake(sc);
	mtx_unlock(&sc->mtx);
	taskqueue_enqueue_timeout(sc->tq, &sc->task, 1);
	return (0);
}

static device_method_t yogatablet_methods[] = {
	DEVMETHOD(device_probe, yogatablet_probe),
	DEVMETHOD(device_attach, yogatablet_attach),
	DEVMETHOD(device_detach, yogatablet_detach),
	DEVMETHOD(device_suspend, yogatablet_suspend),
	DEVMETHOD(device_resume, yogatablet_resume),
	DEVMETHOD_END
};

static driver_t yogatablet_driver = {
	"yogatablet", yogatablet_methods, sizeof(struct yogatablet_softc)
};

DRIVER_MODULE(yogatablet, pci, yogatablet_driver, NULL, NULL);
MODULE_DEPEND(yogatablet, acpi, 1, 1, 1);
MODULE_DEPEND(yogatablet, evdev, 1, 1, 1);
