setenv kernel_filename "zImage"
setenv fdt_filename "meson8b-odroidc1.dtb"
setenv bootargs "console=ttyAML0,115200n8 earlyprintk root=/dev/mmcblk0p2 rootfstype=ext4 rootwait rw"

echo "Loading Kernel..."
fatload mmc 0:1 ${kernel_addr_r} ${kernel_filename}
echo "Loading FDT..."
fatload mmc 0:1 ${fdt_addr_r} ${fdt_filename}

echo "Booting ODROID-C1 System..."
bootz ${kernel_addr_r} - ${fdt_addr_r}
