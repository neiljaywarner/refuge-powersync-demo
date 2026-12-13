# Patrol Android wiring (after `flutter create . --platforms=android`)

Patrol CLI **4.10.0** drives tests listed under `integration_test/`. After
generating the Android platform once, apply these native hooks so
`patrol test` compiles on an emulator (e.g. `emulator-5558`).

## `android/app/build.gradle.kts`

Inside `defaultConfig`:

```kotlin
testInstrumentationRunner = "pl.leancode.patrol.PatrolJUnitRunner"
testInstrumentationRunnerArguments["clearPackageData"] = "true"
```

Add:

```kotlin
compileOptions {
    isCoreLibraryDesugaringEnabled = true
    // keep existing sourceCompatibility / targetCompatibility
}

testOptions {
    execution = "ANDROIDX_TEST_ORCHESTRATOR"
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    androidTestUtil("androidx.test:orchestrator:1.5.1")
}
```

## `android/app/src/androidTest/java/com/example/refuge_powersync_demo/MainActivityTest.java`

Use the parameterized JUnit runner from the [Patrol example](https://github.com/leancodepl/patrol/blob/master/packages/patrol/example/android/app/src/androidTest/java/pl/leancode/patrol/example/MainActivityTest.java), changing the package to `com.example.refuge_powersync_demo` and `MainActivity.class` to this app’s `MainActivity`.