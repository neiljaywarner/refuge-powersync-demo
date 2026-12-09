# 0007 Feature modules are a typed config

> Commit your work to the Lord, and your plans will be established.
> — Proverbs 16:3

> **Tiny Prayer:** Keep each module honest: what is switched off should neither appear nor sync, and what is shared should stay available to the people it is for.

Courses, community, direct messages, and comments are flags on `FeatureConfig`. A disabled module is left out of the rail and out of `syncTables`. Turning community off also turns off messages and comments. The checked-in PowerSync file is the full community configuration. A narrower deployment has to follow `syncTables` instead of shipping queries for modules that are off.
