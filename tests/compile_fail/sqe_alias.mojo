from mojix.io_uring import Sqe, SQE128
from mojix.utils import DTypeArray


def both(mut x: DTypeArray, mut y: DTypeArray):
    pass


def probe(mut sqe: Sqe[SQE128]):
    ref cmd = sqe.cmd()
    both(cmd, sqe._big_sqe)


def main():
    pass
