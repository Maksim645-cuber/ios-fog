# Fog Hardware Audit

Source: `dtb/fog-live.dtb` and `dtb/dmesg-twrp.txt` from the 3 GiB Redmi 10C.

## Wi-Fi and Bluetooth

The WLAN node is `/soc/qcom,icnss@C800000`, compatible `qcom,icnss`. It has
the WLAN IOMMU, eight WLAN interrupts, regulator supplies and a fixed WLAN MSA
region. The log confirms `icnss c800000.qcom,icnss` probes successfully. The
DT does not identify WCN3950 or ath10k.

Bluetooth is `/soc/bt_wcn3990`, compatible `qca,wcn3990`, with its BTFM
endpoint on `/soc/slim@a5c0000/wcn3990` and compatible `qcom,btfmslim_slave`.
The live dump therefore identifies the WCN3990 family, not WCN3950.

A working XNU Wi-Fi path needs the WCN firmware/NVRAM, ICNSS power and MSA
bring-up, QMI/QRTR service messages and a real `IO80211Family`/`ifnet` adapter.
`xnu/patches/0099-spes-modem-wifi.patch` only adds Qualcomm transport and
modem-side support; it does not implement WCN3990 firmware loading or an
802.11 interface. Creating an `en0` placeholder would not provide internet.

## Audio and Speaker

The audio subsystem is Qualcomm LPASS/Q6:

- `/soc/qcom,lpass@ab00000`, firmware `adsp`, PAS id 1;
- `/soc/qcom,msm-audio-apr`, APR service for the ADSP;
- `/soc/qcom,msm-audio-apr/qcom,q6core-audio`, with LPI/MI2S pin groups;
- `/soc/slim@a5c0000`, the SLIMbus controller.

The external speaker amplifier is `/soc/i2c@4a84000/aw87xxx_pa_58@58`,
compatible `awinic,aw87xxx_pa`, address `0x58`, status `okay`. The two
`wsa881x-i2c-codec` nodes at `0x0e` and `0x44` are disabled. No `tfa98xx`
node is present. The log shows LPASS/ADSP and fastrpc setup, but no complete
speaker codec/audio-card probe.

Working audio requires ADSP firmware, APR/AVS or QMI service setup, LPASS
MI2S/SLIMbus routing, AW87xxx register programming and an Apple audio
personality/CoreAudio endpoint. The current patches contain no such driver.

## Touch and Console

The active touch device in this dump is Focaltech FT8642/FTS on SPI SE0. The
existing `0101-fog-novatek-spi-touch.patch` targets the disabled Novatek path;
its GPIO and SE0 wiring match, but its command protocol does not. A real
FT8642 SPI driver must be implemented before claiming working touch.

`tools/build-fog-ios.sh` already passes `sweetfb_noconsole=1`, so the iOS image
does not intentionally draw the kernel console over the framebuffer.

## Existing Network Work

`0072`-`0077` are USB/DWC3 and USB ECM work. They do not provide Wi-Fi and do
not need to be enabled for the WCN3990 path. A practical order is: port ICNSS
power/MSA and firmware transport, add a minimal WCN control/data path, then
connect it to XNU `ifnet`; audio should be developed separately against the
ADSP/APR and AW87xxx hardware.

The USB patches are also not plug-and-play for this handset. `0072` hardcodes
the older DWC3 base `0x0a600000`, while the live fog DT uses the USB controller
at `0x04e00000`. `mkadt.py` does not currently describe a USB node, so the
existing USB ECM series must be retargeted and validated before claiming `en0`.
