do_install:append() {
    install -d ${D}${sysconfdir}/systemd/system.conf.d
    cat <<'EOF' > ${D}${sysconfdir}/systemd/system.conf.d/10-watchdog.conf
[Manager]
RuntimeWatchdogSec=15s
RebootWatchdogSec=2min
EOF
}

FILES:${PN}:append = " ${sysconfdir}/systemd/system.conf.d/10-watchdog.conf"
