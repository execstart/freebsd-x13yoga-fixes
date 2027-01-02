/* Prints the battery's remaining capacity (mWh) and rate (mW), read-only. */
#include <sys/types.h>
#include <sys/ioctl.h>
#include <dev/acpica/acpiio.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
int
main(void)
{
	union acpi_battery_ioctl_arg a;
	int fd;

	memset(&a, 0, sizeof(a));
	a.unit = 0;
	if ((fd = open("/dev/acpi", O_RDONLY)) < 0 ||
	    ioctl(fd, ACPIIO_BATT_GET_BST, &a) < 0) {
		perror("battery");
		return (1);
	}
	printf("%u %u\n", a.bst.cap, a.bst.rate);
	return (0);
}
