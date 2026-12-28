Import("env")
import os

# The USB library includes FS.h, but PlatformIO doesn't add that folder by itself.
pkg = env.PioPlatform().get_package_dir("framework-arduinoespressif32")
env.Append(CPPPATH=[os.path.join(pkg, "libraries", "FS", "src")])

# Keep the folders of the PC that builds it out of the firmware
for folder in ("PROJECT_PACKAGES_DIR", "PROJECT_DIR"):
    env.Append(CCFLAGS=["-fmacro-prefix-map=%s=." % env.subst("$" + folder)])
