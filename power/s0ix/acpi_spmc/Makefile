# acpi_spmc(4) from FreeBSD main, built against the patched 15.1 sources:
#   make SYSDIR=/path/to/patched/sys
KMOD=	acpi_spmc
SRCS=	acpi_spmc.c
SRCS+=	opt_acpi.h acpi_if.h bus_if.h device_if.h

.include <bsd.kmod.mk>
