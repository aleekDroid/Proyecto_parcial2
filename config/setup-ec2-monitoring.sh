#!/usr/bin/env bash
set -euo pipefail

echo "=== Instalando Agente de Monitoreo OpenTelemetry Collector en Ubuntu EC2 ==="

: "${OPENOBSERVE_ENDPOINT:?Define OPENOBSERVE_ENDPOINT, por ejemplo http://127.0.0.1:5080/api/default}"
: "${OPENOBSERVE_AUTH_TOKEN:?Define OPENOBSERVE_AUTH_TOKEN con Basic y el valor Base64 de usuario:contraseña}"
if [[ ! "$OPENOBSERVE_AUTH_TOKEN" =~ ^Basic\ [A-Za-z0-9+/]+=*$ ]]; then
    echo "OPENOBSERVE_AUTH_TOKEN debe tener el formato Basic <base64(usuario:contraseña)>." >&2
    exit 1
fi
if [[ ! "$OPENOBSERVE_ENDPOINT" =~ ^https?://[A-Za-z0-9._:/-]+$ ]]; then
    echo "OPENOBSERVE_ENDPOINT no es una URL válida para esta configuración." >&2
    exit 1
fi

OTEL_VERSION="0.95.0"
DEB_FILE="otelcol-contrib_${OTEL_VERSION}_linux_amd64.deb"

if ! command -v otelcol-contrib &> /dev/null; then
    echo "Descargando paquete otelcol-contrib v${OTEL_VERSION}..."
    wget -q "https://github.com/open-telemetry/opentelemetry-collector-releases/releases/download/v${OTEL_VERSION}/${DEB_FILE}"
    sudo dpkg -i "${DEB_FILE}"
    rm -f "${DEB_FILE}"
fi

echo "Copiando archivo de configuracion..."
sudo mkdir -p /etc/otelcol-contrib
sudo cp ./config/otel-collector-ec2.yaml /etc/otelcol-contrib/config.yaml

echo "Configurando variables de entorno de systemd..."
sudo mkdir -p /etc/systemd/system/otelcol-contrib.service.d/
printf 'OPENOBSERVE_ENDPOINT="%s"\nOPENOBSERVE_AUTH_TOKEN="%s"\n' \
    "${OPENOBSERVE_ENDPOINT%/}" "$OPENOBSERVE_AUTH_TOKEN" | \
    sudo install -m 600 /dev/stdin /etc/otelcol-contrib/openobserve.env
cat <<EOF | sudo tee /etc/systemd/system/otelcol-contrib.service.d/override.conf
[Service]
EnvironmentFile=/etc/otelcol-contrib/openobserve.env
EOF

echo "Reiniciando servicio otelcol-contrib..."
sudo systemctl daemon-reload
sudo systemctl enable otelcol-contrib
sudo systemctl restart otelcol-contrib
sudo systemctl is-active --quiet otelcol-contrib

echo "=== Servicio activo. Verifica los datos en OpenObserve y los errores con journalctl -u otelcol-contrib. ==="
