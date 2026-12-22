<img src="AWDL.iconset/icon_128x128.png" width="72" alt="">

# AWDL

Turn Apple Wireless Direct Link (AWDL) on or off from the macOS menu bar. Run a [three-minute Wi-Fi test](#test-your-wi-fi) to see whether disabling AWDL reduces ping spikes on your Mac.

<p align="center">
  <img src="docs/badges/version.svg" alt="version: 1.1">
  <a href="LICENSE"><img src="docs/badges/license.svg" alt="license: MIT"></a>
  <img src="docs/badges/platform.svg" alt="platform: macOS">
  <img src="docs/badges/size.svg" alt="size: ~0.5 MB">
  <img src="docs/badges/dependencies.svg" alt="dependencies: none">
</p>

<p align="center">
  <img src="docs/menu-bar.gif" width="340" alt="AWDL switching off and back on, with a slash across the menu bar icon while off">
</p>

Each dot below shows how long a ping took to travel from a Mac to its Wi-Fi router and back. Higher dots mean longer delays. The three panels show consecutive minutes on the same network.

With **AWDL on**, latency spiked roughly every half second. With **AWDL off**, a brief burst of delays gave way to a nearly flat line. The regular spikes returned when **AWDL came back on**.

![Three consecutive minutes of Wi-Fi pings. With AWDL off, the regular spikes disappear after a short burst. They return when AWDL is switched back on.](docs/latency.svg)

## What is AWDL?

Apple Wireless Direct Link (AWDL) lets nearby Apple devices communicate over Wi-Fi without going through a router. Turning off `awdl0` leaves your Mac connected to its Wi-Fi network.

## What could be affected?

Turning off AWDL can interrupt features that rely on a direct wireless connection between devices.

| Feature | What you might notice |
| --- | --- |
| [AirDrop](https://support.apple.com/en-ie/guide/security-pdf/sec2261183f4/web) | Nearby devices may disappear, and transfers in progress may stop. |
| [AirPlay](https://support.apple.com/en-gb/guide/deployment/-dep9151c4ace/web) | Direct streaming or mirroring to Apple TV may fail. AirPlay over a shared network can still work. |
| [Auto Unlock](https://support.apple.com/en-mo/guide/security/sec6ab47ebfc/web) | Your Apple Watch may no longer unlock your Mac. |
| [iPhone Mirroring](https://support.apple.com/en-mo/guide/security/sec6ab47ebfc/web) | Your Mac may fail to connect to your iPhone. |

Finish any active transfers before switching AWDL off. If a feature stops working, turn AWDL back on and reconnect.

## Try it on your Mac

1. Install Apple's Command Line Tools with `xcode-select --install` if you don't already have them.
2. On GitHub, choose **Code → Download ZIP** and unzip the file.
3. Open Terminal in the extracted folder and run the following commands.

```sh
sh build.sh
open AWDL.app
```

Drag `AWDL.app` into Applications to keep it.

**Outside a test, quitting leaves AWDL in its current state.** Turn it back on before you quit if you need AirDrop or another feature that uses it.

macOS may turn AWDL back on after sleep. The app checks every four seconds and updates the icon. Outside a test, it won't turn AWDL off again on its own.

## What the graph shows

The router answered all 3,414 pings. With AWDL on, delays spiked about every 524 ms.

| AWDL | Full minute, p95 | Last 45 s, p95 | Pings over 20 ms in last 45 s |
| --- | ---: | ---: | ---: |
| On | 82.8 ms | 83.1 ms | 247 of 852 |
| Off | 40.1 ms | 4.9 ms | 2 of 851 |
| Back on | 82.5 ms | 81.7 ms | 238 of 853 |

With AWDL off, 81 of the 83 replies over 20 ms came in the first 15 seconds. The graph shows the full minute. The last two columns leave out the first 15 seconds of all three runs for comparison.

The script sent pings at random intervals of 36 to 64 ms and checked `awdl0` throughout. The test covered one Mac on one network. It didn't measure call quality or identify which service triggered the spikes.

## Test your Wi-Fi

Choose **Test Wi-Fi latency…** in the menu bar, then **Start**. The app pings your local IPv4 router for one minute with AWDL on, one minute off, then one minute back on. Keep Wi-Fi as your primary connection. A VPN or a router that blocks pings can prevent the test from running.

Finish any AirDrop transfers first. The test may ask for administrator permission when it changes AWDL. It tries to restore the original setting when it finishes, when you cancel or when you close the window. Check the icon after a crash or force quit.

The graph shows all three minutes. Each comparison skips the first 15 seconds of each run. The app reports an improvement only if both On runs have at least 5% of replies over 20 ms and switching AWDL off cuts that share by at least half and lowers p95 by at least 10 ms in both comparisons.

These thresholds are a rule of thumb. A 524 ms pattern is a separate observation. The test keeps samples in memory and stops sending pings when it ends.

### Check manually in Terminal

In **System Settings → Wi-Fi → Details → TCP/IP**, find the address next to **Router**. Substitute it for the example address below and run the command in Terminal.

```sh
ping -i 0.2 -c 300 192.168.1.1
```

Run the command three times with AWDL on, off, then on again. Keep the Mac in the same spot and avoid starting large downloads during the test. Look for repeated jumps in reply times. If they continue with AWDL off, turn it back on and check for a weak signal or Wi-Fi congestion.

## What runs with administrator privileges?

macOS asks for permission the first time you use the switch. The app uses the deprecated `AuthorizationExecuteWithPrivileges` API to start a shell with administrator privileges. The shell reads from a pipe and runs only these two commands.

```sh
/sbin/ifconfig awdl0 down
/sbin/ifconfig awdl0 up
```

The shell exits when the pipe closes. macOS may ask for permission again next time. The app doesn't store your password or install a background service.

See [AWDL.m](AWDL.m) for the shell code and [build.sh](build.sh) for the local signing step.

To turn AWDL back on without the app, run `sudo /sbin/ifconfig awdl0 up` in Terminal.

## FAQ

### Why does my Mac have Wi-Fi latency spikes every 500 ms?

AWDL is one possible cause. In [one test](#what-the-graph-shows), pings to the local router spiked every 524 ms with AWDL on. The spikes stopped with AWDL off and returned when it came back on. The timing alone can't tell you what's happening on your Mac.

### How can I test whether AWDL is causing Wi-Fi jitter?

Choose **Test Wi-Fi latency… → Start**. Compare the middle plot (Off) with both outer plots (On). If the middle plot shows fewer spikes and a lower p95, try the same activity again with AWDL off. [How the test works](#test-your-wi-fi)

### Can AWDL cause stuttering during video calls or cloud gaming?

Delays between your Mac and router can disrupt real-time audio and video even on a fast internet connection. If the stutter continues with AWDL off, turn it back on. The test only measures the Wi-Fi link to your router, so it can't rule out delays elsewhere.

### Can I disable AWDL without using Terminal?

Yes, once you've [built the app](#try-it-on-your-mac). Click the menu bar icon and switch AWDL off. macOS asks for administrator permission the first time. A slash through the icon means `awdl0` is off.

### Does turning off AWDL affect AirDrop?

Yes. Nearby devices may disappear and active transfers can stop. Turn AWDL back on before using AirDrop. [Other features that may be affected](#what-could-be-affected)

## License

[MIT](LICENSE) © 2026 Alessandro Oliva
