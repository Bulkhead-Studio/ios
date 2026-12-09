# Drydock (`infra/drydock`)

Shared build, Wi-Fi `devicectl` beta deployment, and TestFlight tooling for all vessels in `bulkhead-studio/ios`.

## Usage

```sh
# 1. Configure local signing once (gitignored):
cp Config/LocalSigning.xcconfig.example Config/LocalSigning.xcconfig

# 2. Build, install, and launch any app over Wi-Fi on a Developer Mode iPhone:
./infra/drydock/deploy-wifi.sh apps/tare Tare studio.bulkhead.dev.tare
```
