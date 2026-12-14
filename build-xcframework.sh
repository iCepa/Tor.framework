#!/bin/sh

set -eo pipefail

PATH=$PATH:/usr/local/bin:/usr/local/opt/gettext/bin:/usr/local/opt/automake/bin:/usr/local/opt/aclocal/bin:/opt/homebrew/bin

XZ_VERSION="v5.8.4"
OPENSSL_VERSION="openssl-4.1.1"
LIBEVENT_VERSION="release-2.1.13-stable"
TOR_VERSION="tor-0.4.9.18"
ARTI_MOBILE_VERSION="arti-1.7.0"
ARTI_VERSION="main"


cd "$(dirname "$0")"
ROOT="$(pwd -P)"

DEBUG=""
WITH_CTOR=""
WITH_ARTI=""

while getopts acdl flag
do
    case "$flag" in
        d) DEBUG="1";;
        c) WITH_CTOR="1";;
        a) WITH_ARTI="1";;
    esac
done

if [ -z $DEBUG ]; then
    BUILDDIR="$(mktemp -d)"
else
    set -x
    BUILDDIR="$ROOT/build"
    mkdir -p "$BUILDDIR"
fi

echo "Build dir: $BUILDDIR"

build_liblzma() {
    SDK=$1
    ARCH=$2
    MIN=$3

    SOURCE="$BUILDDIR/xz"
    LOG="$BUILDDIR/liblzma-$SDK-$ARCH.log"

    if [ ! -d "$SOURCE" ]; then
        echo "- Check out XZ project"

        cd "$BUILDDIR"
        git clone --recursive --shallow-submodules --depth 1 --branch "$XZ_VERSION" https://github.com/tukaani-project/xz.git >> "$LOG" 2>&1
    fi

    echo "- Build liblzma for $ARCH ($SDK)"

    cd "$SOURCE"

    if [ -f Makefile ]; then
        make distclean >> "$LOG" 2>&1
    fi

    # Generate the configure script.
    if [ ! -f ./configure ]; then
        LIBTOOLIZE=glibtoolize
        ./autogen.sh >> "$LOG" 2>&1
    fi

    SDKPATH="$(xcrun --sdk ${SDK} --show-sdk-path)"
    CLANG="$(xcrun -f --sdk ${SDK} clang)"

    ./configure \
        --disable-shared \
        --enable-static \
        --disable-doc \
        --disable-scripts \
        --disable-xz \
        --disable-xzdec \
        --disable-lzmadec \
        --disable-lzmainfo \
        --disable-lzma-links \
        --prefix "$BUILDDIR/$SDK/liblzma-$ARCH" \
        CC="$CLANG -arch ${ARCH}" \
        CPP="$CLANG -E -arch ${ARCH}" \
        CFLAGS="-isysroot ${SDKPATH} -m$SDK-version-min=$MIN -fembed-bitcode -Wno-unknown-warning-option" \
        LDFLAGS="-isysroot ${SDKPATH} -fembed-bitcode" \
        cross_compiling="yes" \
        ac_cv_func_clock_gettime="no" \
        >> "$LOG" 2>&1

    make -j$(sysctl -n hw.logicalcpu_max) >> "$LOG" 2>&1
    make install >> "$LOG" 2>&1
}

build_libssl() {
    SDK=$1
    ARCH=$2
    MIN=$3

    SOURCE="$BUILDDIR/openssl"
    LOG="$BUILDDIR/libssl-$SDK-$ARCH.log"

    if [ ! -d "$SOURCE" ]; then
        echo "- Check out OpenSSL project"

        cd "$BUILDDIR"
        git clone --recursive --shallow-submodules --depth 1 --branch "$OPENSSL_VERSION" https://github.com/openssl/openssl.git >> "$LOG" 2>&1
    fi

    echo "- Build OpenSSL for $ARCH ($SDK)"

    cd "$SOURCE"

    if [ -f Makefile ]; then
        make distclean >> "$LOG" 2>&1
    fi

    if [ "$SDK" = "iphoneos" ]; then
        if [ "$ARCH" = "arm64" ]; then
            PLATFORM_FLAGS="no-async zlib-dynamic enable-ec_nistp_64_gcc_128"
            CONFIG="ios64-xcrun"
        elif [ "$ARCH" = "armv7" ]; then
            PLATFORM_FLAGS="no-async zlib-dynamic"
            CONFIG="ios-xcrun"
        else
            echo "OpenSSL configuration error: $ARCH on $SDK not supported!"
        fi
    elif [ "$SDK" = "iphonesimulator" ]; then
        if [ "$ARCH" = "arm64" ]; then
            PLATFORM_FLAGS="no-async zlib-dynamic enable-ec_nistp_64_gcc_128"
            CONFIG="iossimulator-xcrun"
        elif [ "$ARCH" = "i386" ]; then
            PLATFORM_FLAGS="no-asm"
            CONFIG="iossimulator-xcrun"
        elif [ "$ARCH" = "x86_64" ]; then
            PLATFORM_FLAGS="no-asm enable-ec_nistp_64_gcc_128"
            CONFIG="iossimulator-xcrun"
        else
            echo "OpenSSL configuration error: $ARCH on $SDK not supported!"
        fi
    elif [ "$SDK" = "macosx" ]; then
        if [ "$ARCH" = "i386" ]; then
            PLATFORM_FLAGS="no-asm"
            CONFIG="darwin-i386-cc"
        elif [ "$ARCH" = "x86_64" ]; then
            PLATFORM_FLAGS="no-asm enable-ec_nistp_64_gcc_128"
            CONFIG="darwin64-x86_64-cc"
        elif [ "$ARCH" = "arm64" ]; then
            PLATFORM_FLAGS="no-asm enable-ec_nistp_64_gcc_128"
            CONFIG="darwin64-arm64-cc"
        else
            echo "OpenSSL configuration error: $ARCH on $SDK not supported!"
        fi
    fi

    if [ -n "$CONFIG" ]; then
        ./Configure \
            no-shared \
            no-tls1 no-tls1_1 \
            no-ocsp no-nextprotoneg no-psk no-srp no-ts \
            no-cmp no-cms no-ct \
            no-dgram no-dtls no-http no-quic no-srtp \
            no-argon2 no-aria no-bf no-blake2 no-camellia no-cast no-des no-dsa \
            no-gost no-idea no-integrity-only-ciphers no-md2 no-md4 no-mdc2 \
            no-ml-dsa no-ocb no-rc2 no-rc4 no-rc5 no-rmd160 no-scrypt no-seed \
            no-siphash no-slh-dsa no-sm2 no-sm3 no-sm4 no-whirlpool \
            no-ec2m no-ssl-trace no-tls-deprecated-ec \
            no-siv \
            no-apps no-async no-comp no-ktls no-legacy no-ui-console no-zlib \
            ${PLATFORM_FLAGS} \
            --prefix="$BUILDDIR/$SDK/libssl-$ARCH" \
            ${CONFIG} \
            CC="$(xcrun --sdk $SDK --find clang) -isysroot $(xcrun --sdk $SDK --show-sdk-path) -arch ${ARCH} -m$SDK-version-min=$MIN -fembed-bitcode" \
            >> "$LOG" 2>&1

        make depend >> "$LOG" 2>&1
        make "-j$(sysctl -n hw.logicalcpu_max)" build_libs >> "$LOG" 2>&1
        make install_dev >> "$LOG" 2>&1
    fi
}

build_libevent() {
    SDK=$1
    ARCH=$2
    MIN=$3

    SOURCE="$BUILDDIR/libevent"
    LOG="$BUILDDIR/libevent-$SDK-$ARCH.log"

    if [ ! -d "$SOURCE" ]; then
        echo "- Check out libevent project"

        cd "$BUILDDIR"
        git clone --recursive --shallow-submodules --depth 1 --branch "$LIBEVENT_VERSION" https://github.com/libevent/libevent.git >> "$LOG" 2>&1
    fi

    echo "- Build libevent for $ARCH ($SDK)"

    cd "$SOURCE"

    if [ -f Makefile ]; then
        make distclean >> "$LOG" 2>&1
    fi

    # Generate the configure script.
    if [ ! -f ./configure ]; then
        ./autogen.sh >> "$LOG" 2>&1
    fi

    CLANG="$(xcrun -f --sdk ${SDK} clang)"
    SDKPATH="$(xcrun --sdk ${SDK} --show-sdk-path)"
    DEST="$BUILDDIR/$SDK/libevent-$ARCH"

    ./configure \
        --disable-shared \
        --disable-openssl \
        --disable-libevent-regress \
        --disable-samples \
        --disable-doxygen-html \
        --enable-static \
        --enable-gcc-hardening \
        --disable-debug-mode \
        --prefix="$DEST" \
        CC="$CLANG -arch ${ARCH}" \
        CPP="$CLANG -E -arch ${ARCH}" \
        CFLAGS="-isysroot ${SDKPATH} -m$SDK-version-min=$MIN -fembed-bitcode" \
        LDFLAGS="-isysroot ${SDKPATH} -L$DEST -fembed-bitcode" \
        cross_compiling="yes" \
        ac_cv_func_clock_gettime="no" \
        ac_cv_func_pipe2="no" \
        >> "$LOG" 2>&1

    make -j$(sysctl -n hw.logicalcpu_max) >> "$LOG" 2>&1
    make install >> "$LOG" 2>&1
}

build_libtor() {
    SDK=$1
    ARCH=$2
    MIN=$3
    NO_LZMA=$4

    SOURCE="$BUILDDIR/tor"

    if [ -z "$NO_LZMA" ]; then
        LOG="$BUILDDIR/libtor-$SDK-$ARCH.log"
        LZMA="yes"
        DEST="$BUILDDIR/$SDK/libtor-$ARCH"
    else
        LOG="$BUILDDIR/libtor-nolzma-$SDK-$ARCH.log"
        LZMA="no"
        DEST="$BUILDDIR/$SDK/libtor-nolzma-$ARCH"
    fi

    if [ ! -d "$SOURCE" ]; then
        echo "- Check out Tor project"

        cd "$BUILDDIR"
        git clone --recursive --shallow-submodules --depth 1 --branch "$TOR_VERSION" https://gitlab.torproject.org/tpo/core/tor.git >> "$LOG" 2>&1
    fi

    if [ -z "$NO_LZMA" ]; then
        echo "- Build libtor for $ARCH ($SDK)"
    else
        echo "- Build libtor-nolzma for $ARCH ($SDK)"
    fi

    cd "$SOURCE"

    if [ -f Makefile ]; then
        make distclean >> "$LOG" 2>&1
    fi

    ## Apply patches:
    git restore . >> "$LOG" 2>&1
    git apply "$ROOT/Tor/mmap-cache.patch" >> "$LOG" 2>&1
    git apply "$ROOT/Tor/log_unsafe_socks_warning.patch" >> "$LOG" 2>&1

    # Generate the configure script.
    if [ ! -f ./configure ]; then
        # FIXME: This fixes `Tor/tor/autogen.sh`. Check if that was changed and remove this patch.
        sed -i'.backup' -e 's/all,error/no-obsolete,error/' autogen.sh

        ./autogen.sh >> "$LOG" 2>&1

        # FIXME: Undoes the patch. Remove, when it becomes unnecessary.
        rm autogen.sh && mv autogen.sh.backup autogen.sh
    fi

    CLANG="$(xcrun -f --sdk ${SDK} clang)"
    SDKPATH="$(xcrun --sdk ${SDK} --show-sdk-path)"

    ./configure \
        --enable-silent-rules \
        --enable-pic \
        --disable-module-relay \
        --disable-module-dirauth \
        --disable-tool-name-check \
        --disable-unittests \
        --enable-static-openssl \
        --enable-static-libevent \
        --disable-asciidoc \
        --disable-system-torrc \
        --disable-linker-hardening \
        --disable-dependency-tracking \
        --disable-manpage \
        --disable-html-manual \
        --disable-gcc-warnings-advisory \
        --enable-lzma="$LZMA" \
        --disable-zstd \
        --with-libevent-dir="$BUILDDIR/$SDK/libevent-$ARCH" \
        --with-openssl-dir="$BUILDDIR/$SDK/libssl-$ARCH" \
        --prefix="$DEST" \
        CC="$CLANG -arch ${ARCH} -isysroot ${SDKPATH}" \
        CPP="$CLANG -E -arch ${ARCH} -isysroot ${SDKPATH}" \
        CPPFLAGS="-fembed-bitcode -Isrc/core -I$BUILDDIR/$SDK/libssl-$ARCH/include -I$BUILDDIR/$SDK/libevent-$ARCH/include -m$SDK-version-min=$MIN" \
        LDFLAGS="-lz -fembed-bitcode" \
        LZMA_CFLAGS="-I$BUILDDIR/$SDK/liblzma-$ARCH/include" \
        LZMA_LIBS="$BUILDDIR/$SDK/liblzma-$ARCH/lib/liblzma.a" \
        cross_compiling="yes" \
        ac_cv_func__NSGetEnviron="no" \
        ac_cv_func_clock_gettime="no" \
        ac_cv_func_getentropy="no" \
        ac_cv_func_pipe2="no" \
        >> "$LOG" 2>&1

    # There seems to be a race condition with the above configure and the later cp.
    # Just sleep a little so the correct file is copied and delete the old one before.
    sleep 2
    rm -f src/lib/cc/orconfig.h >> "$LOG" 2>&1
    cp orconfig.h "src/lib/cc/" >> "$LOG" 2>&1

    make libtor.a -j$(sysctl -n hw.logicalcpu_max) V=1 >> "$LOG" 2>&1

    mkdir -p "$DEST/lib" >> "$LOG" 2>&1
    mkdir -p "$DEST/include" >> "$LOG" 2>&1
    mv libtor.a "$DEST/lib" >> "$LOG" 2>&1
    rsync --archive --include='*.h' -f 'hide,! */' --prune-empty-dirs src/* "$DEST/include" >> "$LOG" 2>&1
    cp orconfig.h "$DEST/include/" >> "$LOG" 2>&1

    mv micro-revision.i "$DEST" >> "$LOG" 2>&1
}

rust_target() {
    SDK=$1
    ARCH=$2

    export IPHONEOS_DEPLOYMENT_TARGET=15.0
    export MACOSX_DEPLOYMENT_TARGET=12.0

    TARGET="aarch64-apple-ios"

    if [ "${SDK:-iphoneos}" = "macosx" ]; then
        if [ "${ARCH:-x86}" = "arm64" ]; then
            TARGET="aarch64-apple-darwin"
        else
            TARGET="x86_64-apple-darwin"
        fi
    elif [ "${SDK:-iphoneos}" = "iphonesimulator" ]; then
        if [ "${ARCH:-x86}" = "arm64" ]; then
            TARGET="aarch64-apple-ios-sim"
        else
            TARGET="x86_64-apple-ios"
        fi
    fi
}

build_libarti() {
    SDK=$1
    ARCH=$2

    SOURCE="$BUILDDIR/arti-mobile-ex"
    LOG="$BUILDDIR/arti-$SDK-$ARCH.log"

    if [ ! -d "$SOURCE" ]; then
        echo "- Check out arti-mobile-ex project"

        cd "$BUILDDIR"
        git clone --recursive --shallow-submodules --depth 1 --branch "$ARTI_MOBILE_VERSION" https://gitlab.com/guardianproject/tormobile/arti-mobile-ex.git >> "$LOG" 2>&1
    fi

    echo "- Build arti-mobile-ex for $ARCH ($SDK)"

    cd "$SOURCE/common"

    rust_target $SDK $ARCH

    cargo build --locked --target "$TARGET" --release --target-dir "$BUILDDIR/$SDK/libarti-$ARCH" >> "$LOG" 2>&1

    mkdir -p "$BUILDDIR/$SDK/libarti-$ARCH/lib" >> "$LOG" 2>&1
    mv "$BUILDDIR/$SDK/libarti-$ARCH/$TARGET/release/libarti_mobile_ex.a" "$BUILDDIR/$SDK/libarti-$ARCH/lib/" >> "$LOG" 2>&1
}

### Experimental! Not working.
#build_libartirpc() {
#    SDK=$1
#    ARCH=$2
#
#    SOURCE="$BUILDDIR/arti"
#    LOG="$BUILDDIR/artirpc-$SDK-$ARCH.log"
#
#    if [ ! -d "$SOURCE" ]; then
#        echo "- Check out arti project"
#
#        cd "$BUILDDIR"
#        git clone --recursive --shallow-submodules --depth 1 --branch "$ARTI_VERSION" https://gitlab.torproject.org/tpo/core/arti.git >> "$LOG" 2>&1
#    fi
#
#    echo "- Build arti-rpc-client-core for $ARCH ($SDK)"
#
#    cd "$SOURCE"
#
#    rust_target $SDK $ARCH
#
#    cargo build --locked --package arti-rpc-client-core --features=full --target "$TARGET" --release --target-dir "$BUILDDIR/$SDK/libartirpc-$ARCH" >> "$LOG" 2>&1
#
#    mkdir -p "$BUILDDIR/$SDK/libartirpc-$ARCH/lib" >> "$LOG" 2>&1
#    mv "$BUILDDIR/$SDK/libartirpc-$ARCH/$TARGET/release/libarti_rpc_client_core.a" "$BUILDDIR/$SDK/libartirpc-$ARCH/lib/" >> "$LOG" 2>&1
#}

fatten() {
    NAME=$1
    SDK=$2
    LIB=${3:-$NAME}

    LOG="$BUILDDIR/framework.log"

    echo "- Fatten $LIB in $NAME ($SDK)"

    mkdir -p "$BUILDDIR/$SDK/$NAME/lib" >> "$LOG" 2>&1

    lipo \
        -arch arm64 "$BUILDDIR/$SDK/$NAME-arm64/lib/$LIB.a" \
        -arch x86_64 "$BUILDDIR/$SDK/$NAME-x86_64/lib/$LIB.a" \
        -create -output "$BUILDDIR/$SDK/$NAME/lib/$LIB.a" >> "$LOG" 2>&1
}

create_static_lib() {
    SDK=$1
    IS_FAT=$2
    NO_LZMA=$3

    LOG="$BUILDDIR/framework.log"

    if [ -z "$NO_LZMA" ]; then
        NAME="tor"
    else
        NAME="tor-nolzma"
    fi

    if [ -z "$IS_FAT" ]; then
        echo "- Create static library for $SDK"
        POSTFIX="-arm64"
    else
        echo "- Create static library for fat $SDK"
        POSTFIX=""
    fi

    if [ -z "$NO_LZMA" ]; then
        LIBS=("$BUILDDIR/$SDK/libssl$POSTFIX/lib/libssl.a" \
            "$BUILDDIR/$SDK/libssl$POSTFIX/lib/libcrypto.a" \
            "$BUILDDIR/$SDK/libevent$POSTFIX/lib/libevent.a" \
            "$BUILDDIR/$SDK/liblzma$POSTFIX/lib/liblzma.a" \
            "$BUILDDIR/$SDK/libtor$POSTFIX/lib/libtor.a")
    else
        LIBS=("$BUILDDIR/$SDK/libssl$POSTFIX/lib/libssl.a" \
            "$BUILDDIR/$SDK/libssl$POSTFIX/lib/libcrypto.a" \
            "$BUILDDIR/$SDK/libevent$POSTFIX/lib/libevent.a" \
            "$BUILDDIR/$SDK/libtor-nolzma$POSTFIX/lib/libtor.a")
    fi

    libtool -static -o "$BUILDDIR/$SDK/$NAME.a" "${LIBS[@]}" >> "$LOG" 2>&1

    HEADERS=("$BUILDDIR/$SDK/libssl-arm64/include"/* \
        "$BUILDDIR/$SDK/libevent-arm64/include"/* \
        "$BUILDDIR/$SDK/libtor-arm64/include"/*)

    if [ ! -z "$NO_LZMA" ]; then
        HEADERS=("$BUILDDIR/$SDK/liblzma-arm64/include"/* "${HEADERS[@]}")
    fi

    HDR_DEST="$BUILDDIR/$SDK/$NAME-headers"
    rm -rf "$HDR_DEST" >> "$LOG" 2>&1
    mkdir -p "$HDR_DEST" >> "$LOG" 2>&1
    cp -r "${HEADERS[@]}" "$HDR_DEST" >> "$LOG" 2>&1

    # Make sure all `#import` statements point to local header files, so we can get
    # rid of the need to inject `HEADER_SEARCH_PATHS`.
    "$ROOT/fix_includes.pl" "$HDR_DEST" >> "$LOG" 2>&1
}

create_static_lib_a() {
    SDK=$1
    IS_FAT=$2

    LOG="$BUILDDIR/framework.log"

    NAME="arti"

    if [ -z "$IS_FAT" ]; then
        echo "- Create static library for $SDK"

        POSTFIX="-arm64"
    else
        echo "- Create static library for fat $SDK"

        POSTFIX=""
    fi

    LIBS=("$BUILDDIR/$SDK/libarti$POSTFIX/lib/libarti_mobile_ex.a")
#        "$BUILDDIR/$SDK/libartirpc$POSTFIX/lib/libarti_rpc_client_core.a")

    libtool -static -o "$BUILDDIR/$SDK/$NAME.a" "${LIBS[@]}" >> "$LOG" 2>&1

    HDR_DEST="$BUILDDIR/$SDK/$NAME-headers"
    rm -rf "$HDR_DEST" >> "$LOG" 2>&1
    mkdir -p "$HDR_DEST" >> "$LOG" 2>&1

    cd "$BUILDDIR/arti-mobile-ex/common"
    cbindgen --lang c --output "$HDR_DEST/arti-mobile.h" src/apple.rs >> "$LOG" 2>&1

#    cp "$BUILDDIR/arti/crates/arti-rpc-client-core/arti-rpc-client-core.h" \
#    "$HDR_DEST" >> "$LOG" 2>&1
}

create_xcframework() {
    NAMES=$1

    LOG="$BUILDDIR/framework.log"

    for name in $NAMES
    do
        echo "- Create xcframework for $name"

        rm -rf "$ROOT/$name.xcframework" "$ROOT/$name.xcframework.zip" >> "$LOG" 2>&1

        xcodebuild -create-xcframework \
            -library "$BUILDDIR/iphoneos/$name.a" -headers "$BUILDDIR/iphoneos/$name-headers" \
            -library "$BUILDDIR/iphonesimulator/$name.a" -headers "$BUILDDIR/iphonesimulator/$name-headers" \
            -library "$BUILDDIR/macosx/$name.a" -headers "$BUILDDIR/macosx/$name-headers" \
            -output "$ROOT/$name.xcframework" >> "$LOG" 2>&1

        cd "$ROOT"

        zip -r -y -9 "$name.xcframework.zip" "$name.xcframework" >> "$LOG" 2>&1
        shasum -a 256 "$name.xcframework.zip"
    done
}

if [ ! -z $WITH_CTOR ]; then
    build_liblzma       iphoneos            arm64           15.0
    build_libssl        iphoneos            arm64           15.0
    build_libevent      iphoneos            arm64           15.0
    build_libtor        iphoneos            arm64           15.0
    build_libtor        iphoneos            arm64           15.0    nolzma
    create_static_lib   iphoneos
    create_static_lib   iphoneos            ""              nolzma

    build_liblzma       iphonesimulator     arm64           15.0
    build_liblzma       iphonesimulator     x86_64          15.0
    fatten              liblzma             iphonesimulator
    build_libssl        iphonesimulator     arm64           15.0
    build_libssl        iphonesimulator     x86_64          15.0
    fatten              libssl              iphonesimulator
    fatten              libssl              iphonesimulator libcrypto
    build_libevent      iphonesimulator     arm64           15.0
    build_libevent      iphonesimulator     x86_64          15.0
    fatten              libevent            iphonesimulator
    build_libtor        iphonesimulator     arm64           15.0
    build_libtor        iphonesimulator     x86_64          15.0
    fatten              libtor              iphonesimulator
    build_libtor        iphonesimulator     arm64           15.0    nolzma
    build_libtor        iphonesimulator     x86_64          15.0    nolzma
    fatten              libtor-nolzma       iphonesimulator libtor
    create_static_lib   iphonesimulator     fat
    create_static_lib   iphonesimulator     fat             nolzma

    build_liblzma       macosx              arm64           12.0
    build_liblzma       macosx              x86_64          12.0
    fatten              liblzma             macosx
    build_libssl        macosx              arm64           12.0
    build_libssl        macosx              x86_64          12.0
    fatten              libssl              macosx
    fatten              libssl              macosx          libcrypto
    build_libevent      macosx              arm64           12.0
    build_libevent      macosx              x86_64          12.0
    fatten              libevent            macosx
    build_libtor        macosx              arm64           12.0
    build_libtor        macosx              x86_64          12.0
    fatten              libtor              macosx
    build_libtor        macosx              arm64           12.0    nolzma
    build_libtor        macosx              x86_64          12.0    nolzma
    fatten              libtor-nolzma       macosx          libtor
    create_static_lib   macosx              fat
    create_static_lib   macosx              fat             nolzma
    create_xcframework  "tor tor-nolzma"
fi

if [ ! -z $WITH_ARTI ]; then
    build_libarti       iphoneos            arm64
#    build_libartirpc    iphoneos            arm64
    create_static_lib_a iphoneos
    build_libarti       iphonesimulator     arm64
    build_libarti       iphonesimulator     x86_64
    fatten              libarti             iphonesimulator libarti_mobile_ex
#    build_libartirpc    iphonesimulator     arm64
#    build_libartirpc    iphonesimulator     x86_64
#    fatten              libartirpc          iphonesimulator libarti_rpc_client_core
    create_static_lib_a iphonesimulator     fat
    build_libarti       macosx              arm64
    build_libarti       macosx              x86_64
    fatten              libarti             macosx          libarti_mobile_ex
#    build_libartirpc    macosx              arm64
#    build_libartirpc    macosx              x86_64
#    fatten              libartirpc          macosx          libarti_rpc_client_core
    create_static_lib_a macosx              fat
    create_xcframework  arti
fi

if [ -z $DEBUG ]; then
    rm -rf "$BUILDDIR"
fi
