FROM debian:bookworm-slim
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends samba smbclient \
    && rm -rf /var/lib/apt/lists/*
COPY Samba/dsdt.conf /etc/samba/dsdt.conf
COPY Samba/Prepare-Directories.sh Tests/Test-Samba.sh /opt/dsdt/
WORKDIR /opt/dsdt
ENTRYPOINT ["/bin/bash", "Test-Samba.sh"]
