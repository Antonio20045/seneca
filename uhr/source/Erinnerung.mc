import Toybox.Background;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.Time;

(:background)
module Erinnerung {
    function liste() as Array {
        var er = Stand.daten()["er"];
        return Probe.ergaenzen(er instanceof Array ? er : []);
    }

    function schluessel(e as Array) as String {
        return (e[0] as Number).toString() + (e[1] as String);
    }

    function zeigbar(e as Array) as Boolean {
        return !"li".equals(e[3]) || !System.getDeviceSettings().phoneConnected;
    }

    function gueltig(e as Object?) as Boolean {
        if (!(e instanceof Array) || e.size() < 4) {
            return false;
        }
        return e[0] instanceof Number && e[1] instanceof String && e[2] instanceof String;
    }

    function zeigen() as Array? {
        var alle = liste();
        var jetzt = Zeit.jetzt();
        var faellig = [] as Array<Array>;
        for (var i = 0; i < alle.size(); i += 1) {
            if (!gueltig(alle[i])) {
                continue;
            }
            var e = alle[i] as Array;
            var um = e[0] as Number;
            if (um <= jetzt + Regeln.ERINNERN_VOR_S && um > jetzt - Regeln.ERINNERN_NACH_S && zeigbar(e)) {
                faellig.add(e);
            }
        }
        if (faellig.size() == 0 || Mitteilung.ruhig()) {
            return null;
        }
        var gezeigt = Speicher.lesen("eg", []) as Array;
        var neu = null as Array?;
        for (var i = 0; i < faellig.size(); i += 1) {
            var s = schluessel(faellig[i]);
            if (gezeigt.indexOf(s) < 0) {
                gezeigt.add(s);
                neu = faellig[i];
            }
        }
        if (neu == null) {
            return null;
        }
        while (gezeigt.size() > Regeln.ERINNERN_MERKEN) {
            gezeigt = gezeigt.slice(1, null);
        }
        Speicher.schreiben("eg", gezeigt);
        if (Toybox has :Notifications) {
            try {
                Notifications.showNotification(neu[1] as String, neu[2] as String, {:dismissPrevious => false});
            } catch (e) {
                return neu;
            }
        }
        return neu;
    }

    function naechste(jetzt as Number) as Number? {
        var alle = liste();
        var gezeigt = Speicher.lesen("eg", []) as Array;
        for (var i = 0; i < alle.size(); i += 1) {
            if (!gueltig(alle[i])) {
                continue;
            }
            var e = alle[i] as Array;
            if ((e[0] as Number) > jetzt + Regeln.ERINNERN_VOR_S && gezeigt.indexOf(schluessel(e)) < 0) {
                return e[0] as Number;
            }
        }
        return null;
    }

    function wecken() as Void {
        var jetzt = Zeit.jetzt();
        var ziel = jetzt + Regeln.abfrageS();
        var termin = naechste(jetzt);
        if (termin != null && termin < ziel + Regeln.WECK_ABSTAND_S) {
            ziel = termin;
        }
        var geplant = Background.getTemporalEventRegisteredTime();
        if (geplant instanceof Time.Moment && geplant.value() > jetzt && geplant.value() < ziel) {
            ziel = geplant.value();
        }
        var letztes = Background.getLastTemporalEventTime();
        var frueh = letztes != null ? letztes.value() + Regeln.WECK_ABSTAND_S : jetzt;
        if (ziel < frueh) {
            ziel = frueh;
        }
        try {
            Background.registerForTemporalEvent(new Time.Moment(ziel));
        } catch (e) {
            dauernd();
        }
    }

    function dauernd() as Void {
        try {
            Background.registerForTemporalEvent(new Time.Duration(Regeln.abfrageS()));
        } catch (e) {
            return;
        }
    }
}

(:debug, :background)
module Probe {
    function ergaenzen(liste as Array) as Array {
        var um = Speicher.lesen("ep", null);
        if (!(um instanceof Number)) {
            um = Zeit.jetzt() + Regeln.PROBE_S;
            Speicher.schreiben("ep", um);
        }
        var mit = liste.slice(0, null);
        mit.add([um, "In 2 Min: Probe-Termin", Zeit.uhrzeit(um as Number) + " · Simulator", "e"]);
        return mit;
    }
}

(:release, :background)
module Probe {
    function ergaenzen(liste as Array) as Array {
        return liste;
    }
}
