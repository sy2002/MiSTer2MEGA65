# Where this copy of M2M comes from

A core that is built with MiSTer2MEGA65 starts as a copy of the template, and from then on it changes that copy as it needs. This file is the record: which version the copy started from, and what changed in `M2M/` since. Whoever wants to know why a file in `M2M/` differs from the template's reads it here, and so does an agent that looks for the fixes of a newer template version (`UPGRADING.md` of the template explains how).

## The start

- Template: MiSTer2MEGA65, https://github.com/sy2002/MiSTer2MEGA65
- Version: V2.1.0
- Commit:
- Copied on:

In the template itself the last two lines are empty. Fill them in when you start a core: the commit of the template and the date. If you cloned the template, `git rev-parse HEAD` shows the commit before your first own one. If you used GitHub's "Use this template", the first commit of your repository is a new one that the template does not know. Then ask for the commit on the same day with `git ls-remote https://github.com/sy2002/MiSTer2MEGA65.git HEAD`. Such a repository shares no history with the template, so write it down now.

## Changes to `M2M/` in this core

One row per change, written in the commit that makes it. Mark the changed places in the code with a comment `CORE-CHANGE` followed by the name of the row, so that the rows can be found from the code and the code from the rows:

```
-- CORE-CHANGE network: the core can send and receive with the network chip
```

| Name | What and why | Files |
| --- | --- | --- |

## Taken over from newer versions of the template

One row per card of `doc/upgrading/` that this core took over after its start.

| Card | From version | Date | Notes |
| --- | --- | --- | --- |
