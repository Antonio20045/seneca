import Toybox.Lang;
import Toybox.System;

(:debug, :background, :glance)
module Protokoll {
    var lesungen as Number = 0;
    var abfragen as Number = 0;

    function ereignis(name as String) as Void {
        System.println(System.getTimer().toString() + " ms  " + name + "  [Stand abgefragt " + abfragen.toString() + "x, davon aus Speicher geladen " + lesungen.toString() + "x]");
    }

    function gelesen(schluessel as String) as Void {
        if ("stand".equals(schluessel)) {
            lesungen += 1;
        }
    }

    function abgefragt() as Void {
        abfragen += 1;
    }
}

(:release, :background, :glance)
module Protokoll {
    function ereignis(name as String) as Void {
    }

    function gelesen(schluessel as String) as Void {
    }

    function abgefragt() as Void {
    }
}
