import Toybox.Activity;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

// Shows the off-course distance while following a course and alerts (tone
// and vibration) when you leave the course. The distance is shown in meters
// or yards depending on the distance unit configured on the watch. The alert
// only fires while the activity timer is running and, by default, after you
// have been on course at least once (you usually start an activity somewhere
// off the route).
//
// Note on offCourseDistance: the watch reports 0 as long as it has not
// flagged you as off course, also at the start of an activity before it has
// matched your position to the course. Once flagged, it reports the real
// distance, starting at about 20 m. Coming back it counts down to 0 before
// the watch flags you as on course again. So a small value does not reliably
// mean "on course", see updateHasBeenOnCourse().
//
// The alert behaviour is configured in the Connect IQ app / Garmin Express,
// see resources/settings/. The defaults live in properties.xml.
class OffRouteAlertView extends WatchUi.SimpleDataField {

    // Length of each vibration pulse (milliseconds). One pulse per second.
    const VIBRATION_PULSE_MILLISECONDS = 500;

    // The watch does not report off-course distances between 0 and about
    // 20 m when you leave the course, so a lower alert distance is useless.
    const MIN_ALERT_DISTANCE_METERS = 20;
    // Below this value (meters) you count as on course: the alert is reset so
    // that the next time you leave the course it alerts again. Being lower
    // than MIN_ALERT_DISTANCE_METERS avoids repeated alerts from GPS jitter.
    const BACK_ON_COURSE_DISTANCE_METERS = 10;
    // How far you have to move on course (meters) before you count as "on
    // course once", see updateHasBeenOnCourse().
    const ON_COURSE_CONFIRM_DISTANCE_METERS = 25;
    // Position.QUALITY_USABLE. Not referenced by name because using the
    // Position module requires the Positioning permission.
    const GPS_QUALITY_USABLE = 3;

    const METERS_PER_YARD = 0.9144;
    const NO_VALUE = "--";

    // Settings, see loadSettings().
    // Alert when the off-course distance goes above this value (meters).
    hidden var _alertDistanceMeters = 25;
    // How long the alert vibrates (one pulse per second).
    hidden var _vibrationDurationSeconds = 5;
    hidden var _isVibrationEnabled = true;
    // Single tone when the alert starts.
    hidden var _isToneEnabled = true;
    // No alerts until you have been on course for the first time.
    hidden var _waitUntilOnCourse = true;

    hidden var _isMetric = true;

    hidden var _hasBeenOnCourse = false;
    // Elapsed distance (meters) when the current on-course stretch started,
    // null when not on course. Only used until _hasBeenOnCourse is true.
    hidden var _onCourseSinceMeters = null;
    hidden var _isOffCourse = false;
    hidden var _alertSecondsRemaining = 0;
    hidden var _canVibrate = false;
    hidden var _canPlayTone = false;
    hidden var _vibrationPulse = null;

    function initialize() {
        SimpleDataField.initialize();

        _isMetric = (System.getDeviceSettings().distanceUnits == System.UNIT_METRIC);
        label = WatchUi.loadResource(_isMetric ? Rez.Strings.labelMeters : Rez.Strings.labelYards);

        _canPlayTone = (Attention has :playTone);
        _canVibrate = (Attention has :vibrate);
        if (_canVibrate) {
            _vibrationPulse = [ new Attention.VibeProfile(100, VIBRATION_PULSE_MILLISECONDS) ];
        }

        loadSettings();
    }

    // Called on start and from OffRouteAlertApp.onSettingsChanged() when new
    // settings are synced from the phone.
    function loadSettings() as Void {
        _alertDistanceMeters        = readNumberSetting("alertDistanceMeters", 25);
        _vibrationDurationSeconds   = readNumberSetting("vibrationDurationSeconds", 5);
        _isVibrationEnabled         = readBooleanSetting("vibrationEnabled", true);
        _isToneEnabled              = readBooleanSetting("toneEnabled", true);
        _waitUntilOnCourse          = readBooleanSetting("waitUntilOnCourse", true);

        // Stored values from older versions can be below the minimum.
        if (_alertDistanceMeters < MIN_ALERT_DISTANCE_METERS) {
            _alertDistanceMeters = MIN_ALERT_DISTANCE_METERS;
        }
    }

    // Called when the activity is reset (saved or discarded), in case the
    // data field is reused for the next activity.
    function onTimerReset() as Void {
        _hasBeenOnCourse = false;
        _onCourseSinceMeters = null;
        _isOffCourse = false;
        _alertSecondsRemaining = 0;
    }

    // Called by the watch about once per second.
    function compute(info as Activity.Info) {
        var offCourseDistanceMeters = (info has :offCourseDistance) ? info.offCourseDistance : null;
        var isTimerRunning = (info.timerState == Activity.TIMER_STATE_ON);
        var hasGoodGps = (info has :currentLocationAccuracy)
            && info.currentLocationAccuracy != null
            && info.currentLocationAccuracy >= GPS_QUALITY_USABLE;

        if (!_hasBeenOnCourse) {
            updateHasBeenOnCourse(offCourseDistanceMeters, isTimerRunning, hasGoodGps, info.elapsedDistance);
        }
        updateOffCourseAlert(offCourseDistanceMeters, isTimerRunning);

        log(info, offCourseDistanceMeters);

        if (offCourseDistanceMeters == null) {
            return NO_VALUE;
        }
        return toDisplayUnit(offCourseDistanceMeters);
    }

    // As the watch reports 0 at the start of an activity until it flags you
    // as off course, a single small value is not enough. You only count as
    // "on course once" after moving ON_COURSE_CONFIRM_DISTANCE_METERS with
    // the timer running, a usable GPS fix and the off-course distance staying
    // below BACK_ON_COURSE_DISTANCE_METERS. Anything else starts over.
    hidden function updateHasBeenOnCourse(offCourseDistanceMeters, isTimerRunning, hasGoodGps, elapsedDistanceMeters) as Void {
        var isOnCourse = isTimerRunning && hasGoodGps
            && offCourseDistanceMeters != null
            && offCourseDistanceMeters < BACK_ON_COURSE_DISTANCE_METERS
            && elapsedDistanceMeters != null;
        if (!isOnCourse) {
            _onCourseSinceMeters = null;
        } else if (_onCourseSinceMeters == null) {
            _onCourseSinceMeters = elapsedDistanceMeters;
        } else if (elapsedDistanceMeters - _onCourseSinceMeters >= ON_COURSE_CONFIRM_DISTANCE_METERS) {
            _hasBeenOnCourse = true;
        }
    }

    hidden function updateOffCourseAlert(offCourseDistanceMeters, isTimerRunning) as Void {
        var isWaitingForCourse = _waitUntilOnCourse && !_hasBeenOnCourse;
        if (isWaitingForCourse || !isTimerRunning || offCourseDistanceMeters == null) {
            // Not yet on course, paused, not started or no course: stop any
            // running alert and forget the off-course state so that we alert
            // again if still off course after resuming.
            _isOffCourse = false;
            _alertSecondsRemaining = 0;
            return;
        }

        if (_isOffCourse) {
            if (offCourseDistanceMeters < BACK_ON_COURSE_DISTANCE_METERS) {
                _isOffCourse = false;
                _alertSecondsRemaining = 0;
            }
        } else if (offCourseDistanceMeters > _alertDistanceMeters) {
            _isOffCourse = true;
            _alertSecondsRemaining = _vibrationDurationSeconds;
            playTone();
        }

        if (_alertSecondsRemaining > 0) {
            _alertSecondsRemaining--;
            vibrate();
        }
    }

    // Played once when the alert starts.
    hidden function playTone() as Void {
        if (_isToneEnabled && _canPlayTone && System.getDeviceSettings().tonesOn) {
            Attention.playTone(Attention.TONE_ALERT_HI);
        }
    }

    hidden function vibrate() as Void {
        if (_isVibrationEnabled && _canVibrate && System.getDeviceSettings().vibrateOn) {
            Attention.vibrate(_vibrationPulse);
        }
    }

    // Converts meters to the unit configured on the watch, rounded to a whole number.
    hidden function toDisplayUnit(distanceMeters) as Number {
        var distance = _isMetric ? distanceMeters : distanceMeters / METERS_PER_YARD;
        return (distance + 0.5).toNumber();
    }

    // Debug builds only: writes one CSV line per second. On the watch, the
    // output goes to GARMIN/APPS/LOGS/OffRouteAlert.TXT if that file exists
    // (create an empty file to enable it). Columns: time, timerState,
    // gpsAccuracy, elapsedDistance (m), offCourseDistance (m),
    // hasBeenOnCourse, onCourseSince (m), isOffCourse.
    (:debug)
    hidden function log(info as Activity.Info, offCourseDistanceMeters) as Void {
        var time = System.getClockTime();
        var accuracy = (info has :currentLocationAccuracy) ? info.currentLocationAccuracy : null;
        System.println(Lang.format("$1$:$2$:$3$,$4$,$5$,$6$,$7$,$8$,$9$,$10$", [
            time.hour.format("%02d"), time.min.format("%02d"), time.sec.format("%02d"),
            info.timerState,
            accuracy,
            formatMeters(info.elapsedDistance),
            formatMeters(offCourseDistanceMeters),
            _hasBeenOnCourse,
            formatMeters(_onCourseSinceMeters),
            _isOffCourse
        ]));
    }

    (:release)
    hidden function log(info as Activity.Info, offCourseDistanceMeters) as Void {
    }

    (:debug)
    hidden function formatMeters(meters) as String {
        return (meters == null) ? "" : meters.format("%.1f");
    }

    // Settings can be missing or of an unexpected type (e.g. after an app
    // update), so fall back to the default in that case.
    hidden function readNumberSetting(key as String, defaultValue as Number) as Number {
        var value = Application.Properties.getValue(key);
        if (value instanceof Number) {
            return value;
        }
        if (value instanceof Float || value instanceof Double || value instanceof Long) {
            return value.toNumber();
        }
        return defaultValue;
    }

    hidden function readBooleanSetting(key as String, defaultValue as Boolean) as Boolean {
        var value = Application.Properties.getValue(key);
        if (value instanceof Boolean) {
            return value;
        }
        return defaultValue;
    }
}
