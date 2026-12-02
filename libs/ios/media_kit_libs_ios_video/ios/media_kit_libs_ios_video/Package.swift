// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let libmpvTargets = [
    "Ass",
    "Avcodec",
    "Avfilter",
    "Avformat",
    "Avutil",
    "Dav1d",
    "Freetype",
    "Fribidi",
    "Harfbuzz",
    "Mbedcrypto",
    "Mbedtls",
    "Mbedx509",
    "Mpv",
    "Png16",
    "Swresample",
    "Swscale",
    "Uchardet",
    "Xml2"
]

let libmpvArtifactBase = "https://github.com/ha1o0/libmpv-darwin-build/releases/download/v2.27.0-ios.16/libmpv-xcframeworks_v2.27.0-ios.16_ios-universal-video-full"
let libmpvChecksums = [
    "Ass": "f53ec0e407b84e3deea9e6d0f77c0b51165bef34d3611fa65aa595fba933899a",
    "Avcodec": "ea22ebf1066057d999afa23602dfe0c541abf8a21da1d5e7ce5085f0dd99beda",
    "Avfilter": "4c3b85612d9f3c36588967b0e5ed7b0bc9dbd5fd6a7eb3086ed7456d4fc853ac",
    "Avformat": "901fb6b6b5fa536edb45cdb0b9c7d44b44722b9b063c72ff90d6679796e6aac8",
    "Avutil": "cd77b4a609ef64d19a4269fb55cac69f2b4b995fc39cbe36d3dbc5c2e9c15b5a",
    "Dav1d": "600e6e02f4d884ae596c1804dbfea356291c2fd30e8eab591ba546f019b19511",
    "Freetype": "2dee6a324b4b59b1a6773f9331de834d90cef78f3dbe75197533c3c280ace560",
    "Fribidi": "6a5f47cfae7b8a87faea6aec678913d7dc41165c73dda55e6bf1ecba2ad80849",
    "Harfbuzz": "4066883a22bfc7dfb77e90db8973e3888bc2b29736ff3e1b5c0b772bf4afe9b7",
    "Mbedcrypto": "f30fa275b9bbf23bea215395ae645a4e2d0534181ede59107aef12424987f1d0",
    "Mbedtls": "b6e7c1cf85ff35001bf69ca77213a4ac7ffa64e395c584141916530d73bfaed9",
    "Mbedx509": "4313f7df7e2dd3032351304df39f2ae8bb3d5c84d366e4672fe0e50de2a2ffd4",
    "Mpv": "a5158d23157d977952051b7a5010913140d532c43bb8180690f1de73f19c8cad",
    "Png16": "0d889d7c65cf548a5c8580bb6d5b9f117650fdd804a297ee0559534a0a1806b2",
    "Swresample": "f79397dafda61a8d6b2bb2da6e28a90d816a89facdabfb9a02019b07714b96dd",
    "Swscale": "101aa5d4119abd19e4cfa9e1b7f7420b4c29af522f13f9cf2acb828e46a9e67b",
    "Uchardet": "757423fa6e78a137d75c97d075705ec44be7e8c4365e803270ee9d9e3f9ff576",
    "Xml2": "19aa3387dea34cd1915aa2c16124b043f4117ddd960dbd17fee7ee6259938a61"
]
let libmpvProductTargets: [String] = ["media_kit_libs_ios_video"] + libmpvTargets

let package = Package(
    name: "media_kit_libs_ios_video",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "media-kit-libs-ios-video", targets: libmpvProductTargets),
        .library(name: "Mpv", targets: ["Mpv"])
    ],
    dependencies: [],
    targets: libmpvTargets.map { framework in
        .binaryTarget(
            name: framework,
            url: "\(libmpvArtifactBase)_\(framework).zip",
            checksum: libmpvChecksums[framework]!
        )
    } + [
        .target(
            name: "media_kit_libs_ios_video",
            dependencies: libmpvTargets.map { framework in .target(name: framework) },
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
