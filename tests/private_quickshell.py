"""Start a fixture shell with its own display, home, runtime and bus."""
import socket


def private_shell(root, home, entry):
    for name in ('runtime','config','cache','state','data'):
        (root/name).mkdir(mode=0o700, exist_ok=True)
    env = dict(PATH='/usr/bin', LANG='C.UTF-8', HOME=str(home), XDG_RUNTIME_DIR=str(root/'runtime'),
               XDG_CONFIG_HOME=str(root/'config'), XDG_CACHE_HOME=str(root/'cache'), XDG_STATE_HOME=str(root/'state'),
               XDG_DATA_HOME=str(root/'data'), QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
               QT_QUICK_CONTROLS_STYLE='Basic', QT_NO_XDG_DESKTOP_PORTAL='1', NO_AT_BRIDGE='1',
               DBUS_SESSION_BUS_ADDRESS='unix:path='+str(root/'absent-session'),
               DBUS_SYSTEM_BUS_ADDRESS='unix:path='+str(root/'absent-system'),
               PIPEWIRE_REMOTE='absent', PYTHONDONTWRITEBYTECODE='1', QS_DISABLE_DMABUF='1')
    launch = ['/usr/bin/qs','-p',str(entry)]
    endpoint = root/'bus-probe.sock'
    try:
        with socket.socket(socket.AF_UNIX) as probe:
            probe.bind(str(endpoint))
    except PermissionError:
        # A private bus cannot listen under this sandbox. Both host buses are excluded.
        return launch, env
    finally:
        endpoint.unlink(missing_ok=True)
    return ['dbus-run-session','--',*launch], env
