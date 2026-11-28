import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

(:background)
class Hintergrund extends System.ServiceDelegate {
    function initialize() {
        ServiceDelegate.initialize();
    }

    const NACHT_AB = 1350;
    const NACHT_BIS = 390;

    function onTemporalEvent() as Void {
        var uhr = System.getClockTime();
        var minute = uhr.hour * 60 + uhr.min;
        if (minute >= NACHT_AB || minute < NACHT_BIS) {
            Background.exit(null);
            return;
        }
        Communications.makeWebRequest(Adresse.SERVER + "/seneca/uhr/v1/zifferblatt", null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {"Authorization" => "Bearer " + Adresse.LAUF},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:antwort));
    }

    function antwort(code as Number, daten as Dictionary or String or Null) as Void {
        if (code == 200 && daten instanceof Dictionary) {
            daten["zt"] = Time.now().value();
            Background.exit(daten);
        } else {
            Background.exit(null);
        }
    }
}
