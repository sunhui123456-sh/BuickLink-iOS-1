plugins {
    kotlin("multiplatform")
}

kotlin {
    iosArm64 {
        binaries.framework {
            baseName = "ADBBridge"
            isStatic = true
        }
    }

    sourceSets {
        val commonMain by getting
        val iosMain by creating {
            dependsOn(commonMain)
            dependencies {
                api("com.flyfishxu:kadb:2.2.0")
                api("com.flyfishxu:kadb-mdns:2.2.0")
                implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2")
            }
        }
        val iosArm64Main by getting {
            dependsOn(iosMain)
        }
    }
}
