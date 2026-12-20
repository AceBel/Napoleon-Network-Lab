plugins {
    id("com.android.application")
}

android {
    namespace = "com.example.webrtctest"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.example.webrtctest"
        minSdk = 23
        targetSdk = 28
        versionCode = 1
        versionName = "1.0"

        ndk {
            abiFilters += "arm64-v8a"
        }

        externalNativeBuild {
            cmake {
                cppFlags += "-std=c++17"
                val repoRoot = rootProject.projectDir.parentFile.absolutePath.replace("\\", "/")
                arguments += listOf(
                    "-DLibDataChannel_DIR=$repoRoot/artifacts/android/arm64-v8a/libdatachannel/lib/cmake/LibDataChannel"
                )
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    ndkVersion = "27.2.12479018"

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }
}
