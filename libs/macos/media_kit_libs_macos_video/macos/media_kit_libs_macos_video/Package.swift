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
    "Dovi",
    "Freetype",
    "Fribidi",
    "Glslang",
    "Glslang-default-resource-limits",
    "Harfbuzz",
    "Lcms2",
    "Mbedcrypto",
    "Mbedtls",
    "Mbedx509",
    "MoltenVK",
    "Mpv",
    "Placebo",
    "Png16",
    "SPIRV",
    "SPIRV-Tools-shared",
    "SPVRemapper",
    "Shaderc_shared",
    "Swresample",
    "Swscale",
    "Uchardet",
    "Vulkan",
    "Xml2"
]

let libmpvArtifactBase = "https://github.com/ha1o0/libmpv-darwin-build/releases/download/v2.26.2-macos.4/libmpv-xcframeworks_v2.26.2-macos.4_macos-universal-video-full"
let libmpvChecksums = [
    "Ass": "97f8f4ce9f6bea5d5ddfd6ce18bcbe46874916aff6397d9fecc75f60473aadd9",
    "Avcodec": "b37072e91656af53eae7d9c5ed1ff783943ef195c52dffd88854aeb071a63cd3",
    "Avfilter": "2489d3827403e29b04c0d3acc85309041e77525fd785ff1fcdfd0451c73eb76c",
    "Avformat": "e617652b64c0d68c69ba42f27cb83be118edfdc8313eeda6444a258426d27833",
    "Avutil": "57b3c40cf285ef0cb51a746c3edec62fcbe6677617d6c5a0aebe9d84b6aa0fd4",
    "Dav1d": "a0306de07680cccb6dd742bfce232d8a64c09eb18246fabcc2e511eda8ee3afd",
    "Dovi": "386835d5a13f2ef0596c60b4d34b7469f5bfb957d7032b6aa6902b63fd87237e",
    "Freetype": "9553e108453da5ee1db07fae0298a46a67e76bb9b10bae3b4b8ecce2d81099a2",
    "Fribidi": "8f310eaba025e73671f9ee55c0c48a44f576c298b0a29715dca58e22728faf79",
    "Glslang": "1b1ba2e465232beab30b99356427b33c91b2853fdd42293b63e4fd86950bb7aa",
    "Glslang-default-resource-limits": "5268845d3021296bc2ac5379da18bfd34d7ad62dc481da8f6de16af6e2008f6e",
    "Harfbuzz": "371cb64eb59a2af3a68061f7c5e290d09f6c98f307259f4d4a474e4db70e4386",
    "Lcms2": "67e2eb67a33638a30b56c725d55e8877950829b29b5d43ce48c9f3a87c399121",
    "Mbedcrypto": "b36c7f05aea5ef12caad3cb071e24c25db88a4e35b445af665bc719b0022687c",
    "Mbedtls": "d3bf525ab4e2cf51efd87d355c582e0627cf455d08fed826308887368cf87bd0",
    "Mbedx509": "d54b602e985d995344606dcde3513ebc56dc9dc50ef602f77455c87ee6205ef8",
    "MoltenVK": "6c2bce68a02a98fc10020b3e4c7dc00a085ae867b73582f1a8d17c346a1bb6b0",
    "Mpv": "87b010f2131c5d8449e9e9863bc2a399ae8cb4e19756ed0b40aae8d75ee1bb81",
    "Placebo": "b5d5e7cfa3254d21d87e7307bc049e3899e9757a4068b90beedfb9f32461a57a",
    "Png16": "c4bd346397e5666edd70e5db99345ea939441ca9e22aa55c9efbf338d8fb7534",
    "SPIRV": "5f3a85c198ea6e1d2c622f361ed75bc11a405132e4dd379e04ed8943fad87b09",
    "SPIRV-Tools-shared": "9e0fe4298cd69714186c225fc4b41fd3ffc6478ea4aed610b80d9ace4eb9dda7",
    "SPVRemapper": "9d7c4018a60d2c5e7551c8a903c3202709ef012571a6c9875321e8dfeac5b371",
    "Shaderc_shared": "9b6e8d1bdce794787e1d4fa70c8dcbac439df3e59eaf31e670bf960de3a4d29d",
    "Swresample": "5353bb53bb4de53bbf16f32870ccd8193fea81f978eacc008b0ec03996a68efe",
    "Swscale": "d384c0e8eaa49fabef7e48b69e7defb9dce70e35282f58ae041f8dace12ba7a3",
    "Uchardet": "a525ac81bc75b01b2104e1b44368fde6229a82a457526fe4f3df95a88869495b",
    "Vulkan": "1fbb4ad584f31c0d6ccaed3a53ae3c3f66e779df2b989521f1cba4605455bbf7",
    "Xml2": "eac64db01e8441ff10c421d44530030301524ace21a1ed84251c1956c463fb23"
]
let libmpvProductTargets: [String] = ["media_kit_libs_macos_video"] + libmpvTargets

let package = Package(
    name: "media_kit_libs_macos_video",
    platforms: [
        .macOS("10.9")
    ],
    products: [
        .library(name: "media-kit-libs-macos-video", targets: libmpvProductTargets),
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
            name: "media_kit_libs_macos_video",
            dependencies: libmpvTargets.map { framework in .target(name: framework) },
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
