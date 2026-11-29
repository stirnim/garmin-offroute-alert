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
// The alert behaviour is configured in the Connect IQ app / Garmin Express,
// see resources/settings/. The defaults live in properties.xml.
class OffRouteAlertView extends WatchUi.SimpleDataField {

    // Length of each vibration pulse (milliseconds). One pulse per second.
    const VIBRATION_PULSE_MILLISECONDS = 500;

    const METERS_PER_YARD = 0.9144;
    const NO_VALUE = "--";

    // Settings, see loadSettings().
    // Alert when the off-course distance goes above this value (meters).
    hidden var _alertDistanceMeters = 25;
    // Below this value (meters) you count as on course: the alert is reset so
    // that the next time you leave the course it alerts again. Being lower
    // than the alert distance avoids repeated alerts from GPS jitter.
    hidden var _backOnCourseDistanceMeters = 20;
    // How long the alert vibrates (one pulse per second).
    hidden var _vibrationDurationSeconds = 5;
    hidden var _isVibrationEnabled = true;
    // Single tone when the alert starts.
    hidden var _isToneEnabled = true;
    // No alerts until you have been on course for the first time.
    hidden var _waitUntilOnCourse = true;

    hidden var _isMetric = true;

    hidden var _hasBeenOnCourse = false;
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
        _backOnCourseDistanceMeters = readNumberSetting("backOnCourseDistanceMeters", 20);
        _vibrationDurationSeconds   = readNumberSetting("vibrationDurationSeconds", 5);
        _isVibrationEnabled         = readBooleanSetting("vibrationEnabled", true);
        _isToneEnabled              = readBooleanSetting("toneEnabled", true);
        _waitUntilOnCourse          = readBooleanSetting("waitUntilOnCourse", true);

        // A back-on-course distance above the alert distance would reset and
        // re-trigger the alert every second while in between the two values.
        if (_backOnCourseDistanceMeters > _alertDistanceMeters) {
            _backOnCourseDistanceMeters = _alertDistanceMeters;
        }
    }

    // Called by the watch about once per second.
    function compute(info as Activity.Info) {
        var offCourseDistanceMeters = (info has :offCourseDistance) ? info.offCourseDistance : null;
        var isTimerRunning = (info.timerState == Activity.TIMER_STATE_ON);

        updateOffCourseAlert(offCourseDistanceMeters, isTimerRunning);

        if (offCourseDistanceMeters == null) {
            return NO_VALUE;
        }
        return toDisplayUnit(offCourseDistanceMeters);
    }

    hidden function updateOffCourseAlert(offCourseDistanceMeters, isTimerRunning) as Void {
        // Also counts before the timer is started, e.g. when you stand on the
        // route while waiting to press start.
        if (offCourseDistanceMeters != null && offCourseDistanceMeters < _backOnCourseDistanceMeters) {
            _hasBeenOnCourse = true;
        }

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
            if (offCourseDistanceMeters < _backOnCourseDistanceMeters) {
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
