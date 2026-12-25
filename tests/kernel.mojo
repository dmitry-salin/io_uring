"""Skip tests that need a newer kernel, and say so."""


def kernel_has(feature: StaticString, major: Int, minor: Int) raises -> Bool:
    """Return whether this kernel is new enough, and report a skip if not."""
    var release: String
    with open("/proc/sys/kernel/osrelease", "r") as file:
        release = file.read()
    var parts = release.split(".")
    var found = (Int(parts[0]), Int(parts[1]))
    guard found[0] < major or (found[0] == major and found[1] < minor) else:
        return True
    print(t"SKIPPED {feature}: needs Linux {major}.{minor}")
    return False
