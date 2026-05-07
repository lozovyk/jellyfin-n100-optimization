# LXC Container Configuration for Jellyfin Hardware Acceleration

This file contains the necessary LXC configuration to pass Intel GPU to Jellyfin container for hardware acceleration.

## Configuration File Location

On Proxmox host: `/etc/pve/lxc/YOUR_CONTAINER_ID.conf`

Replace `YOUR_CONTAINER_ID` with your actual container ID (e.g., 100, 101, etc.)

## Required Configuration

Add these lines to your LXC container configuration:

```bash
# Pass Intel GPU device to container
lxc.cgroup2.devices.allow: c 226:0 rwm
lxc.cgroup2.devices.allow: c 226:128 rwm
lxc.mount.entry: /dev/dri dev/dri none bind,optional,create=dir
```

## Explanation

- `lxc.cgroup2.devices.allow: c 226:0 rwm` - Allow access to DRI card0 device
- `lxc.cgroup2.devices.allow: c 226:128 rwm` - Allow access to renderD128 device (used by QSV)
- `lxc.mount.entry: /dev/dri dev/dri none bind,optional,create=dir` - Mount /dev/dri directory into container

## Device Numbers

- `226:0` = /dev/dri/card0 (main GPU device)
- `226:128` = /dev/dri/renderD128 (render node for hardware acceleration)

## After Configuration

1. Restart the container:
```bash
pct stop YOUR_CONTAINER_ID
pct start YOUR_CONTAINER_ID
```

2. Verify GPU is accessible:
```bash
pct exec YOUR_CONTAINER_ID -- ls -la /dev/dri/
```

Expected output:
```
drwxr-xr-x 2 root root        80 May  7 12:00 .
drwxr-xr-x 5 root root       340 May  7 12:00 ..
crw-rw---- 1 root video  226,   0 May  7 12:00 card0
crw-rw---- 1 root render 226, 128 May  7 12:00 renderD128
```

3. Add jellyfin user to required groups:
```bash
pct exec YOUR_CONTAINER_ID -- usermod -aG render jellyfin
pct exec YOUR_CONTAINER_ID -- usermod -aG video jellyfin
pct exec YOUR_CONTAINER_ID -- systemctl restart jellyfin
```

## Troubleshooting

### GPU not visible in container

Check on Proxmox host:
```bash
ls -la /dev/dri/
```

If devices don't exist, Intel GPU driver may not be loaded.

### Permission denied errors

Verify jellyfin user is in correct groups:
```bash
pct exec YOUR_CONTAINER_ID -- groups jellyfin
```

Should include: `render` and `video`

### VAAPI errors

Install required packages in container:
```bash
pct exec YOUR_CONTAINER_ID -- apt update
pct exec YOUR_CONTAINER_ID -- apt install -y vainfo intel-media-va-driver
```

Test VAAPI:
```bash
pct exec YOUR_CONTAINER_ID -- vainfo
```

Should show Intel iHD driver and supported profiles.
