do_install:append() {
    install -d ${D}${sysconfdir}/systemd/system/rauc-mark-good.service.d
    cat <<'EOF' > ${D}${sysconfdir}/systemd/system/rauc-mark-good.service.d/10-healthcheck.conf
[Unit]
RequiresMountsFor=/data

[Service]
ExecStartPre=/bin/sh -c 'grep -q " /data " /proc/mounts && /usr/bin/fw-hello >/dev/null'
EOF
}

FILES:${PN}-mark-good:append = " ${sysconfdir}/systemd/system/rauc-mark-good.service.d/10-healthcheck.conf"
