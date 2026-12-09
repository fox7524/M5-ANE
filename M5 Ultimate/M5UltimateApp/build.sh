#!/bin/bash
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"

APP_NAME="M5 Ultimate"
BUILD_DIR="build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"

echo "[*] macOS App Bundle hazırlanıyor: $APP_DIR"
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

# 1. SMC Donanım Kontrolcüsü ve Objective-C++ Wrapper derleme
echo "[*] SMC Fan Controller & C++ Backend Wrapper derleniyor..."
clang++ -c -std=c++20 -O3 -fobjc-arc "../../M5 Engines/src/smc_fan_controller.mm" -o smc_fan_controller.o -I"../../M5 Engines/include"
clang++ -c -std=c++20 -O3 -fobjc-arc "../../M5 Engines/src/m5_cluster_coordinator.mm" -o m5_cluster_coordinator.o -I"../../M5 Engines/include"
clang++ -c -std=c++20 -O3 -fobjc-arc "../../M5 Engines/src/m5_cluster_discovery.mm" -o m5_cluster_discovery.o -I"../../M5 Engines/include"
clang++ -c -std=c++20 -O3 -fobjc-arc "../../M5 Engines/src/m5_tflops_benchmark.mm" -o m5_tflops_benchmark.o -I"../../M5 Engines/include"
clang++ -c -std=c++20 -O3 -fobjc-arc M5UltimateWrapper.mm -o M5UltimateWrapper.o -I"../../M5 Engines/include"

# 2. ANE Bridge derleme (gerçek Maderix köprüsü — third_party/ANE)
echo "[*] ANE Bridge derleniyor..."
ANE_SRC="../../third_party/ANE/bridge/ane_bridge.m"
if [ ! -f "$ANE_SRC" ]; then
    echo "[-] ANE bridge kaynağı bulunamadı: $ANE_SRC"
    echo "    Klonla: git clone https://github.com/maderix/ANE.git third_party/ANE"
    exit 1
fi
clang -c -O2 -fobjc-arc -I"$(dirname "$ANE_SRC")" "$ANE_SRC" -o ane_bridge.o

# 3. İkon ve Metadata
if [ -f "AppIcon.icns" ]; then
    cp -f AppIcon.icns "$RESOURCES_DIR/"
fi

cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>com.fox.m5ultimate</string>
    <key>CFBundleName</key>
    <string>M5 Ultimate</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
EOF

# 4. Entitlements XML
mkdir -p "$BUILD_DIR"
cat << 'EOF' > "$BUILD_DIR/m5_ents.xml"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.cs.disable-library-validation</key>
    <true/>
    <key>com.apple.security.cs.allow-unsigned-executable-memory</key>
    <true/>
</dict>
</plist>
EOF

# 5. Swift UI derleme ve Linkleme
echo "[*] Swift UI derleniyor ve linkleniyor..."
swiftc App.swift ContentView.swift ProDashboardView.swift BackendManager.swift \
    -import-objc-header M5Ultimate-Bridging-Header.h \
    M5UltimateWrapper.o smc_fan_controller.o m5_cluster_coordinator.o m5_cluster_discovery.o ane_bridge.o m5_tflops_benchmark.o \
    -lc++ \
    -framework IOKit -framework Foundation -framework SwiftUI -framework AppKit -framework IOSurface -framework Metal -framework MetalPerformanceShaders \
    -o "$MACOS_DIR/$APP_NAME"

echo "[*] Kod imzalama (Ad-hoc signing)..."
xattr -cr "$APP_DIR" 2>/dev/null || true
codesign --force --deep --sign - --entitlements "$BUILD_DIR/m5_ents.xml" "$APP_DIR"

echo "[+] Başarıyla Derlendi: $APP_DIR"
