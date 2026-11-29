# @zhongbei/dsh-remoteagent

DeepSeek Harness Host bundle for the RemoteAgent phone app.

## Install

In DSH: **Plugins → Add plugin → local folder**, select this directory, enable `随手派 RemoteAgent`.

Or install from the workspace with the plugin manager:

```bash
# from the DSH GUI/agent tool
plugin_manager install_bundle ./pc/dsh-remoteagent
```

First launch opens `http://127.0.0.1:47821/` with a 6-digit pairing code.
After pairing, the bridge reconnects automatically whenever DSH starts.

## Development

```bash
node --check index.js
curl -s http://127.0.0.1:47821/api/status
```

The bridge has no build step and only uses Node built-ins plus optional DSH
services resolved through the running composition.
