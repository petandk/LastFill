Import("env")
import os

# The USB library includes FS.h, but PlatformIO doesn't add that folder by itself.
pkg = env.PioPlatform().get_package_dir("framework-arduinoespressif32")
env.Append(CPPPATH=[os.path.join(pkg, "libraries", "FS", "src")])
