setenv kernel_filename "zImage"
setenv fdt_filename "exynos5422-odroidxu4.dtb"
setenv bootargs "console=ttySAC2,115200n8 earlyprintk root=/dev/mmcblk1p2 rootfstype=ext4 rootwait rw"

echo "Loading Kernel..."
fatload mmc 0:1 ${kernel_addr_r} ${kernel_filename}
echo "Loading FDT..."
fatload mmc 0:1 ${fdt_addr_r} ${fdt_filename}

echo "Booting ODROID-XU4 System..."
bootz ${kernel_addr_r} - ${fdt_addr_r}
