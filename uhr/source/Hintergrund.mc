import Toybox.Background;
import Toybox.Lang;
import Toybox.System;

(:background)
class Hintergrund extends System.ServiceDelegate {
    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        var uhr = System.getClockTime();
        var minute = uhr.hour * Regeln.MINUTEN_JE_STUNDE + uhr.min;
        if (minute >= Regeln.NACHT_AB || minute < Regeln.NACHT_BIS) {
            Background.exit(null);
            return;
        }
        Abgleich.senden(method(:fertig));
    }

    function fertig() as Void {
        Mitteilung.frage();
        Background.exit(null);
    }
}
