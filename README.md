# ITPP129 Print for macOS

Independent adaptation of [Munbyn Easy Print](https://github.com/austinblade/munbyn-easy-print) by Austin Blade. Modified by dteh on 20 December 2026. This project is unaffiliated with MUNBYN.

Print from the standard macOS print dialog to a Bluetooth MUNBYN ITPP129. The menu bar app runs a local IPP printer and sends TSPL II over Core Bluetooth. It needs neither a USB cable nor pairing in System Settings. It requires macOS 14 or later.

## Everyday printing

1. Switch on the printer, load labels and close any phone app using it. Open **ITPP129 Print** from your user Applications folder. Leave it running. A printer icon appears in the menu bar.
2. Press **⌘P** in Preview or another app and select **MUNBYN ITPP129 Bluetooth**. The queue is named `MUNBYN_ITPP129_BT`.
3. Select **4 × 6 inches, borderless** for US shipping stock. For a 4 × 6 PDF use 100% scale. For metric stock choose **100 × 150 mm**. Check the preview before printing, especially with A4 documents.
4. Click the menu bar printer for the last label preview and job status. **Settings → General → Open at login** is optional. By default the printer link closes after 45 seconds of inactivity. It reconnects on demand.

The app uses the printer's stored darkness and speed, 203 dpi, gap labels and a 3 mm gap by default. Adjust stock and gap under **Settings → Printing**. **Calibrate** consumes labels. **Test Label** prints one diagnostic page.

## Installation

**Apple silicon download.** Get the app ZIP from [Releases](https://github.com/dteh/munbyn-itpp129-macos/releases/latest), extract it and move **ITPP129 Print.app** to your Applications folder. The app is ad-hoc signed and has no Apple notarization. If macOS blocks the downloaded app, use the source build below.

**Build from source.** From a Terminal window, run

```sh
git clone https://github.com/dteh/munbyn-itpp129-macos.git
cd munbyn-itpp129-macos
./scripts/build-app.sh --install
```

The build requires Xcode or Apple's Command Line Tools. The script builds for the current Mac, signs locally, copies to `~/Applications/ITPP129 Print.app` and opens it. To build without installing, omit the flag. To update, quit and move the previous app aside first. macOS may request Bluetooth permission again after a rebuild.

Allow Bluetooth, click **Find printer…** in the menu bar and choose the matching ITPP129 name. Click **Add** under **macOS printer**. Administrator permission may be required. This creates a separate unshared printer. No login item is added automatically.

## If a job doesn't print

- For white speckles in solid areas, try **Settings → Printing → Speed → 2 in/s** while keeping darkness unchanged. This improved the solid black test square on the tested printer and stock.
- Check that the app is running. Look at the [local job list](http://127.0.0.1:8129/) and **Settings → Connection** in the app. The printer can disconnect when idle.
- In **System Settings → Privacy & Security → Bluetooth**, allow ITPP129 Print. Disconnect other devices and power-cycle the printer if needed. Use **Change printer…** if you replace the device.
- Keep the standard uncompressed TSPL II dialect. The other formats are experimental. If the transfer stopped or the app says **Sent, unconfirmed**, check the output before submitting again. A partially transmitted bitmap may require turning the printer off and on.
- A waiting job will retry its connection. Cancel it before switching printers if you no longer want it. Once a label starts transferring it may still print after cancellation. Keep the Mac awake and the app open until completion.
- This is a local user app. The IPP listener binds to 127.0.0.1 only. Local processes can submit jobs and view recent job names. The app retains its last preview in memory. Saving job files to disk is off by default. If enabled, files are under `~/Library/Application Support/ITPP129 Print/Jobs`.

To uninstall, first remove the queue in **Settings → General → Remove from macOS**, disable **Open at login** if enabled, quit and move the app to the Trash. Existing USB or network printers are independent.

## Hardware and verification

The tested QR380A-ITPP129 advertised FEE7. It exposed service FF00 with FF02 for data and FF01 for notifications. Discovery scans by model name, then saves the chosen Core Bluetooth identifier in local preferences. The driver uses acknowledged writes of at most 180 bytes, constrained by the negotiated packet size. It renders a 4 × 6 page to 812 × 1218 dots, rotates landscape labels that fit when turned and sends only inked bands in TSPL bitmap mode 0.

One physical 4 × 6 test PDF printed through CUPS on macOS 26.4 on 20 December 2026. The printer reported DOING and DONE, and the operator confirmed the text and bars. The final status parser was tested against those captured replies including fragmented messages. The app waits up to 20 seconds after transfer for DONE and stops before the next page if completion is missing. Multiple copies, multi-page jobs and other stock sizes have not been verified on paper.

For unit tests with a full Xcode installation, use the following commands. The IPP check requires the running app and does not print.

```sh
./scripts/test.sh
ipptool -t ipp://127.0.0.1:8129/ipp/print get-printer-attributes.test
```

For an optional read-only Bluetooth service inventory, quit the menu bar app and run `./scripts/probe.sh`. The probe asks for its own Bluetooth permission. Its logs under `.build` include local device identifiers.

## Credits

This is an independent GPL-2.0-or-later adaptation of Austin Blade's [Munbyn Easy Print](https://github.com/austinblade/munbyn-easy-print/tree/f48e1b842eff693fdc71b1a714cba0ef2d8ac8cf). It uses that project's IPP server, rasterizer, TSPL encoder, app UI, icon and tests, with a replacement BLE transport and ITPP129-specific settings and status handling. See [notices](THIRD_PARTY_NOTICES.md) and [license](LICENSE). [MUNBYN's specifications](https://pos.munbyn.com/munbyn-itpp129-series-bluetooth-thermal-label-printer/) list TSPL2 and 203 dpi. [LabeLife's protocol notes](https://github.com/thermal-label/labelife/blob/main/docs/protocol/tspl.md) describe related printer families.
