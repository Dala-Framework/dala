# Common fixes

## Android Gradle: "Java/JDK is missing or incompatible" on a healthy JDK

**Symptom:** `mix dala.deploy --native` reports
`Gradle assembleDebug: Java/JDK is missing or incompatible` even though
`mix dala.doctor` shows a working OpenJDK and `JAVA_HOME` is set.

**Cause:** Every `gradlew <task> --no-daemon` run prints the standard Gradle banner
("To honour the JVM settings for this build a single-use Daemon process will be
forked… https://docs.gradle.org/…"). Older `DalaDev.NativeBuild.FailureClassifier`
matched `"gradle"` + `"jvm"` in that banner and misclassified any failing
`--no-daemon` Gradle build as a Java/JDK problem, which hid the actual error.

**Fix:** Read the stage log for the real failure (the diagnostic's `Log:` path, or
the `build.android.gradle` excerpt) and fix that error instead of reinstalling the
JDK. The classifier no longer treats the daemon banner as Java evidence and reports
the actual cause.

## Android build: `AAPT: error: resource mipmap/ic_launcher ... not found`

**Symptom:** Gradle fails at `processDebugResources` with
`Android resource linking failed` /
`AAPT: error: resource mipmap/ic_launcher (aka …) not found`, or the build stops
before Gradle with a `build.android.launcher_icon` diagnostic (and
`mix dala.doctor --section Project` warns that the launcher icon is missing).

**Cause:** `AndroidManifest.xml` references a launcher icon
(`@mipmap/ic_launcher` or `@mipmap/ic_launcher_round`) but
`android/app/src/main/res/` has no matching mipmap files — typical for projects
scaffolded before dala_new templates shipped icons.

**Fix:** From the project root:

```
mix dala.icon
```

(or `mix dala.install` to regenerate project scaffolding with placeholder icons),
then rerun `mix dala.deploy --native`. To see the warning before deploying, run
`mix dala.doctor --section Project`.
