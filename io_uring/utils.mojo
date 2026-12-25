from std.atomic import Atomic, Ordering as AtomicOrdering


def _atomic_load[
    type: DType, //, ordering: AtomicOrdering
](ptr: ImmPointer[Scalar[type], _]) -> Scalar[type]:
    return Atomic[Scalar[type]].load[ordering=ordering](ptr)


def _atomic_store[
    type: DType, //
](ptr: MutPointer[Scalar[type], _], rhs: Scalar[type]):
    Atomic[Scalar[type]].store[ordering=AtomicOrdering.release](ptr, rhs)
