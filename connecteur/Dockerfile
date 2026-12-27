# Module Home Assistant « Connecteur Claude » (construit sur la Raspberry Pi).
FROM alpine:3.22

RUN apk add --no-cache ca-certificates curl grep jq sed tailscale tzdata python3

COPY requirements.txt /opt/connecteur/requirements.txt
RUN python3 -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir --disable-pip-version-check -r /opt/connecteur/requirements.txt

COPY gestion_mcp /opt/connecteur/gestion_mcp
COPY run.sh /run.sh
RUN chmod +x /run.sh

ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 TZ=Europe/Paris
CMD ["/run.sh"]
