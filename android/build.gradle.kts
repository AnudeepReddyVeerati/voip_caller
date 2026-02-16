buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.google.gms:google-services:4.4.2")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir = rootProject.layout.buildDirectory.dir("../build").get()
rootProject.layout.buildDirectory.set(newBuildDir)

subprojects {
    val newSubprojectBuildDir = newBuildDir.dir(project.name)
    project.layout.buildDirectory.set(newSubprojectBuildDir)
}

subprojects {
    project.evaluationDependsOn(":app")
}

// Compatibility fix for older plugins missing `namespace` with AGP 8+.
subprojects {
    if (name == "flutter_foreground_task") {
        plugins.withId("com.android.library") {
            val androidExt = extensions.findByName("android")
            val setNamespace = androidExt?.javaClass?.methods?.firstOrNull {
                it.name == "setNamespace" && it.parameterCount == 1
            }
            if (setNamespace != null) {
                setNamespace.invoke(androidExt, "com.pravera.flutter_foreground_task")
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
