allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    // PP's converted Loop/If graph fails on ORT 1.28/1.29 with scalar
    // output allocation. ORT 1.32 passes the CPU reference with the same graph.
    configurations.configureEach {
        resolutionStrategy.force("com.microsoft.onnxruntime:onnxruntime-android:1.32.0")
    }
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
