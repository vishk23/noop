// Build logic that the app's build script and the app's JVM unit tests share: `app/build.gradle.kts` calls it
// while building, and adds src/main/java to the unit-test sources so the same code is tested there.
// Plain Java without dependencies, so it needs no plugin or artifact beyond what Gradle ships and adds nothing
// to gradle/verification-metadata.xml.
plugins {
    java
}

tasks.withType<JavaCompile>().configureEach {
    options.release.set(17)
    options.encoding = "UTF-8"
}
