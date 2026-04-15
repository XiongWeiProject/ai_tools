import java.util.Properties

// 从 local.properties 注入 dart-defines（供 Flutter 编译期 String.fromEnvironment 使用）
val localPropertiesForDefines = Properties()
val localPropertiesFileForDefines = rootProject.file("local.properties")
if (localPropertiesFileForDefines.exists()) {
    localPropertiesFileForDefines.inputStream().use { localPropertiesForDefines.load(it) }
}
val dartDefinesFromLocal: String? = localPropertiesForDefines.getProperty("dart-defines")?.trim()
    ?.takeIf { it.isNotEmpty() }

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

if (dartDefinesFromLocal != null) {
    subprojects {
        if (name == "app") {
            extra["dart-defines"] = dartDefinesFromLocal
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
