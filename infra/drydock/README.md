# Drydock (`infra/drydock`)

Shared build, Wi-Fi `devicectl` beta deployment, and headless App Store Connect API provisioning for all vessels in `bulkhead-studio/ios`.

## Usage

```sh
# 1. Configure local signing once (gitignored):
cp Config/LocalSigning.xcconfig.example Config/LocalSigning.xcconfig

# 2. Build, install, and launch any app over Wi-Fi on a Developer Mode iPhone:
./infra/drydock/deploy-wifi.sh apps/tare Tare studio.bulkhead.dev.tare
```

## Headless Provisioning (Optional)
Set `ASC_OP_VAULT` + `ASC_OP_ITEM` (1Password CLI item with `.p8` attachment and `issuer-id` field) or `ASC_KEY_PATH` + `ASC_KEY_ID` + `ASC_ISSUER_ID` in gitignored `Config/LocalSigning.xcconfig` (or env). Drydock fetches the `.p8` into a `chmod 600` temp directory and removes it automatically on exit.
