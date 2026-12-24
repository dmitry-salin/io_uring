from mojix.fd import OwnedFd


def consume(var owner: OwnedFd[False]):
    pass


def stale(var owner: OwnedFd[False]):
    var fd = owner.fd()
    consume(owner^)
    print(fd.unsafe_fd())


def main():
    pass
