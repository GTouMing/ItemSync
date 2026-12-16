package github.gtouming.itemsync.sync.trigger;

import java.util.Objects;

public sealed interface TriggerConfig {

    record Alarm(AlarmSchedule schedule) implements TriggerConfig {
        public Alarm {
            Objects.requireNonNull(schedule, "schedule");
        }
    }

    record DirectoryChange() implements TriggerConfig {
    }
}
