# About

Off Course Alert - a Garmin [Connect IQ](https://developer.garmin.com/connect-iq/overview/) data field.

# Goal

Off Course Alert warns you when you leave the course you are navigating.

The data field shows the current off-course distance in meters or yards, depending on the distance unit configured on the watch. `--` means there is no value (e.g. no course loaded).

While the activity timer is running, the watch plays an alert tone once and vibrates for 5 seconds when you are more than 25 m off course. Once you are back within 10 m of the course, the alert is reset and will fire again the next time you leave the course.

As you usually start an activity somewhere off the route, there is no alert until you have been on course at least once. You count as on course once after moving 25 m with the timer running, a usable GPS fix and an off-course distance below 10 m. This is needed because the watch reports an off-course distance of 0 at the start of an activity until it has matched your position to the course.

The tone and the vibration are only used if the device supports them and alert tones / vibration are enabled in the watch settings.

# Settings

The alert can be configured in the Connect IQ app or Garmin Express:

| Setting | Default | Description |
| --- | --- | --- |
| Alert distance (m) | 25 | Alert when farther than this from the course. At least 20 m, as the watch does not report smaller off-course distances when you leave the course. |
| Vibration | on | Vibrate when the alert starts |
| Vibration duration (s) | 5 | How long the watch vibrates (one pulse per second) |
| Alert tone (once at start) | on | Play a single tone when the alert starts |
| No alert until on course once | on | No alert until you have been on course at least once (see above) |

The distances are always in meters, also if the watch is set to statute units.

Note: settings can only be changed for apps installed from the Connect IQ store (including beta apps). Side loaded apps use the defaults.

# Implementation

This app implements a [SimpleDataField](https://developer.garmin.com/connect-iq/api-docs/Toybox/WatchUi/SimpleDataField.html). The layout and font size of the data field is handled automatically by Garmin. It reads `offCourseDistance` from [Activity.Info](https://developer.garmin.com/connect-iq/api-docs/Toybox/Activity/Info.html) and does not write anything to the FIT file.

Debug builds write one CSV line per second (time, timer state, GPS accuracy, elapsed distance, off-course distance, internal state) using `System.println`. On a watch with a side loaded debug build, create an empty file `GARMIN/APPS/LOGS/OffRouteAlert.TXT` to capture it. Release builds (`monkeyc -r`) leave the logging out.

The screenshot below shows the Off Course Alert data field in the "4 Fields" layout in the simulator for the Garmin Forerunner 965:

![0](./screenshot/0.png)

# Installation

## Side Loading

You can build it for your watch yourself and install it using [App Side Loading](https://developer.garmin.com/connect-iq/programmers-guide/getting-started). Copy the compiled binary to the USB mounted Garmin watch into the directory `GARMIN/Apps`. On macOS you can use [OpenMTP](https://openmtp.ganeshrvel.com/), as macOS lacks good MTP (Media Transfer Protocol) support.

Or use the latest pre-built [binary](./build/OffRouteAlert.prg) for Garmin Forerunner 965.

# Version History

- 2026-11-29, Initial version (0.0.0)
- 2026-12-12, Fix alert at activity start, require alert distance of at least 20 m, release builds without logging (0.0.1)
