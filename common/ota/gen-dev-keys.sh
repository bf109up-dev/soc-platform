#!/usr/bin/env bash
# Generate development-only RAUC CA and signing keypair.
# Idempotent: skips generation if key/cert files already exist.
# WARNING: Development/R&D use ONLY. Never use these keys for production.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KEY_DIR="${1:-${ROOT_DIR}/common/ota/keys/dev}"

if [[ -f "${KEY_DIR}/ca.cert.pem" && -f "${KEY_DIR}/development-1.cert.pem" && -f "${KEY_DIR}/private/development-1.key.pem" ]]; then
    echo "[OK] Dev RAUC keys already exist in ${KEY_DIR}"
    exit 0
fi

ORG="SoC Platform Dev"
CA="SoC Platform RAUC Dev CA"

mkdir -p "${KEY_DIR}/private" "${KEY_DIR}/certs"
touch "${KEY_DIR}/index.txt"
[[ -f "${KEY_DIR}/serial" ]] || echo 01 > "${KEY_DIR}/serial"

cat > "${KEY_DIR}/openssl.cnf" <<EOF
[ ca ]
default_ca      = CA_default

[ CA_default ]
dir             = ${KEY_DIR}
database        = \$dir/index.txt
new_certs_dir   = \$dir/certs
certificate     = \$dir/ca.cert.pem
serial          = \$dir/serial
private_key     = \$dir/private/ca.key.pem
RANDFILE        = \$dir/private/.rand

default_startdate = 20200101000000Z
default_enddate   = 20991231235959Z
default_crl_days  = 3650
default_md        = sha256

policy          = policy_any
email_in_dn     = no
name_opt        = ca_default
cert_opt        = ca_default
copy_extensions = none

[ policy_any ]
organizationName = match
commonName       = supplied

[ req ]
default_bits       = 2048
distinguished_name = req_distinguished_name
x509_extensions    = v3_leaf
encrypt_key        = no
default_md         = sha256

[ req_distinguished_name ]
commonName     = Common Name
commonName_max = 64

[ v3_ca ]
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid:always,issuer:always
basicConstraints       = CA:TRUE

[ v3_leaf ]
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid:always,issuer:always
basicConstraints       = CA:FALSE
EOF

OPENSSL_CONF="${KEY_DIR}/openssl.cnf"
export OPENSSL_CONF

openssl req -newkey rsa:2048 -nodes \
    -keyout "${KEY_DIR}/private/ca.key.pem" \
    -out "${KEY_DIR}/ca.csr.pem" \
    -subj "/O=${ORG}/CN=${CA}"

openssl ca -batch -selfsign -extensions v3_ca \
    -in "${KEY_DIR}/ca.csr.pem" \
    -out "${KEY_DIR}/ca.cert.pem" \
    -keyfile "${KEY_DIR}/private/ca.key.pem"

openssl req -newkey rsa:2048 -nodes \
    -keyout "${KEY_DIR}/private/development-1.key.pem" \
    -out "${KEY_DIR}/development-1.csr.pem" \
    -subj "/O=${ORG}/CN=${ORG} Signing-1"

openssl ca -batch -extensions v3_leaf \
    -in "${KEY_DIR}/development-1.csr.pem" \
    -out "${KEY_DIR}/development-1.cert.pem"

chmod 600 "${KEY_DIR}/private/"*.pem
echo "[DONE] Generated dev RAUC keys in ${KEY_DIR}"
