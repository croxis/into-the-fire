# Predict only the pilot's own ship, with our own reconciler rather than netfox rollback

A pilot's client flies its own ship at once and replays its unconfirmed input when the server's state arrives. We use our own `ShipReconciler` instead of netfox rollback because netfox's rollback does not drive our per-zone manual physics stepping. Other ships are not predicted: they are drawn from tick-stamped snapshots about 100 ms behind the newest state. The host never predicts, since it has no latency. (Reason taken from the code docs; the owner to confirm.)
