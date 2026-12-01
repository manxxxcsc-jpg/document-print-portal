plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.documentprintportal.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.documentprintportal"
        minSdk = 24
        targetSdk = 35
        versionCode = 1
        versionName = "1.0.0"
    }

    flavorDimensions += "portal"
    productFlavors {
        create("retailer") {
            dimension = "portal"
            applicationIdSuffix = ".retailer"
            manifestPlaceholders["appLabel"] = "DPP Retailer"
            buildConfigField("String", "PORTAL_URL", "\"https://document-print-portal.pages.dev/customer.html\"")
        }
        create("admin") {
            dimension = "portal"
            applicationIdSuffix = ".admin"
            manifestPlaceholders["appLabel"] = "DPP Admin"
            buildConfigField("String", "PORTAL_URL", "\"https://document-print-portal.pages.dev/admin.html\"")
        }
    }

    buildFeatures {
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}
