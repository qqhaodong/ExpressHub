"""Build the ARM64 offline reader with the DevEco SDK. No toolchains or models ship in git."""

from hashlib import sha256
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "entry/build/ocr"
CPP = ROOT / "entry/src/main/cpp"
MODEL = "chi_sim.traineddata"
LIBRARY = "libexpressocr.so"
SOURCES = {
    "leptonica-1.85.0.tar.gz": (
        "https://codeload.github.com/DanBloomberg/leptonica/tar.gz/refs/tags/1.85.0",
        "c01376bce0379d4ea4bc2ec5d5cbddaa49e2f06f88242619ab8c059e21adf233",
    ),
    "tesseract-5.5.1.tar.gz": (
        "https://codeload.github.com/tesseract-ocr/tesseract/tar.gz/refs/tags/5.5.1",
        "a7a3f2a7420cb6a6a94d80c24163e183cf1d2f1bed2df3bbc397c81808a57237",
    ),
    MODEL: (
        "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/4.1.0/chi_sim.traineddata",
        "a5fcb6f0db1e1d6d8522f39db4e848f05984669172e584e8d76b6b3141e1f730",
    ),
}


def dependency(name):
    target = CACHE / name
    url, expected = SOURCES[name]
    if not target.exists():
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            part = Path(tmp) / name
            subprocess.run(
                ["curl", "--proto", "=https", "--proto-redir", "=https", "-fsSL",
                 "--connect-timeout", "15", "--max-time", "150", "--retry", "3",
                 "--retry-all-errors", "-o", part, url], check=True
            )
            if sha256(part.read_bytes()).hexdigest() != expected:
                raise SystemExit("拒绝使用校验不符的下载文件 " + name)
            part.replace(target)
    if sha256(target.read_bytes()).hexdigest() != expected:
        raise SystemExit(f"请移走校验失败的依赖后重新构建 {target}")
    return target


def compile_reader(work, sdk):
    with tarfile.open(dependency("leptonica-1.85.0.tar.gz")) as archive:
        archive.extractall(work, filter="data")
    with tarfile.open(dependency("tesseract-5.5.1.tar.gz")) as archive:
        archive.extractall(work, filter="data")
    tools = sdk / "build-tools/cmake/bin"
    cmake = tools / "cmake"
    args = [
        "-G", "Ninja", f"-DCMAKE_MAKE_PROGRAM={tools / 'ninja'}",
        f"-DCMAKE_TOOLCHAIN_FILE={sdk / 'build/cmake/ohos.toolchain.cmake'}",
        "-DOHOS_ARCH=arm64-v8a", "-DBUILD_SHARED_LIBS=OFF", "-DCMAKE_BUILD_TYPE=Release",
        "-DCMAKE_POSITION_INDEPENDENT_CODE=ON", f"-DCMAKE_INSTALL_PREFIX={work / 'out'}",
        "-DCMAKE_C_FLAGS_RELEASE=-DNDEBUG -O2 -fvisibility=hidden",
        "-DCMAKE_CXX_FLAGS_RELEASE=-DNDEBUG -O2 -fvisibility=hidden",
    ]

    def build(name, source, target, flags):
        subprocess.run([cmake, "-S", source, "-B", name, *args, *flags], cwd=work, check=True)
        subprocess.run([cmake, "--build", name, "--parallel", str(min(os.cpu_count() or 2, 7)),
                        "--target", target], cwd=work, check=True)

    build("leptonica", "leptonica-1.85.0", "install", [
        f"-DENABLE_{codec}=OFF" for codec in ["ZLIB", "PNG", "GIF", "JPEG", "TIFF", "WEBP", "OPENJPEG"]
    ])
    build("tesseract", "tesseract-5.5.1", "libtesseract", [
        f"-DLeptonica_DIR={work / 'out/lib/cmake/leptonica'}", "-DBUILD_TRAINING_TOOLS=OFF",
        "-DGRAPHICS_DISABLED=ON", "-DDISABLE_TIFF=ON", "-DDISABLE_ARCHIVE=ON", "-DDISABLE_CURL=ON",
        "-DDISABLED_LEGACY_ENGINE=ON", "-DENABLE_NATIVE=OFF", "-DLEPT_TIFF_RESULT=1",
        "-DCMAKE_DISABLE_FIND_PACKAGE_PkgConfig=TRUE", "-DINSTALL_CONFIGS=OFF",
    ])
    build("module", CPP, "expressocr", ["-DOHOS_STL=c++_static", f"-DOCR_DIR={work}"])
    return work / "module" / LIBRARY


def stage_reader(directory):
    """Only stage the runtime library and Chinese model in the isolated Hvigor build."""
    CACHE.mkdir(exist_ok=True, parents=True)
    sdk = Path(os.environ["DEVECO_SDK_HOME"]) / "default/openharmony/native"
    fingerprint = sha256()
    for source in (Path(__file__), CPP / "recognizer.cpp", CPP / "CMakeLists.txt", sdk / "oh-uni-package.json"):
        fingerprint.update(source.read_bytes())
    built = CACHE / fingerprint.hexdigest()
    library = built / LIBRARY
    marker = built / "sha256"
    if not (marker.is_file() and library.is_file() and
            sha256(library.read_bytes()).hexdigest() == marker.read_text().strip()):
        built.mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(dir="/tmp", prefix="express-reader-") as tmp:
            binary = compile_reader(Path(tmp), sdk)
            shutil.copyfile(binary, library)
            marker.write_text(sha256(binary.read_bytes()).hexdigest())
    target = directory / "entry/libs/arm64-v8a"
    target.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(library, target / LIBRARY)
    shutil.copyfile(dependency(MODEL), directory / "entry/src/main/resources/rawfile" / MODEL)
