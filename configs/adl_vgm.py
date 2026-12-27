import ctypes
import sys
import struct

# AMD Variable Graphics Memory (VGM / UMA Carveout) via the undocumented ADL2 API.
#
# Correct call on Ryzen AI 9 H365 + Radeon 880M (tested on Windows 11):
#     python adl_vgm.py set 1 5
#
# Arguments of ADL2_Adapter_GPUUMACarveoutX2_Set(ctx, adapterIndex, mode, optionIndex, &rebootNeeded):
#   mode        = CurrentMode, use 1 for the normal preset mode
#   optionIndex = index into the option array:
#                 0 = Minimum (0 GB)
#                 1 = 1 GB
#                 2 = 2 GB
#                 3 = 4 GB
#                 4 = Medium (8 GB)
#                 5 = High (16 GB)   <-- recommended for 256K full-offload
#                 6 = 24 GB
#
# After running `set 1 5`, reboot once. Before reboot Vulkan still reports the old budget.
# Measured result on H365 + 880M:
#   before: Vulkan 880M 16444 MiB
#   after : Vulkan 880M 24380 MiB total, 23161 MiB free; Windows visible RAM ~15993 MB
#
# Note: the order of the 3rd and 4th arguments matters. `set 5 0` writes
# mode=5, option=0 (Minimum) and silently reverts to the default after reboot.

adl = ctypes.WinDLL('atiadlxx.dll')
MALLOC = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_int)
libc = ctypes.CDLL('msvcrt.dll')
libc.malloc.restype = ctypes.c_void_p
libc.malloc.argtypes = [ctypes.c_size_t]


@MALLOC
def cb(size):
    return libc.malloc(size)


ctx = ctypes.c_void_p()
adl.ADL2_Main_Control_Create.argtypes = [MALLOC, ctypes.c_int, ctypes.POINTER(ctypes.c_void_p)]
adl.ADL2_Main_Control_Create.restype = ctypes.c_int
r = adl.ADL2_Main_Control_Create(cb, 1, ctypes.byref(ctx))
print('create:', r)

info_fn = adl.ADL2_Adapter_GPUUMACarveout_InfoX2_Get
info_fn.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
info_fn.restype = ctypes.c_int


def show_info(tag):
    buf = (ctypes.c_ubyte * 0x518)()
    rr = info_fn(ctx, 0, ctypes.byref(buf))
    raw = bytes(buf)
    head = [struct.unpack_from('<i', raw, i)[0] for i in range(0, 0x18, 4)]
    # First 6 ints in the returned buffer:
    # v2Support, optionCount, DefaultMode, DefaultOption, CurrentMode, CurrentOption
    print(tag, 'ret', rr,
          'v2Support=', head[0], 'optionCount=', head[1],
          'DefaultMode=', head[2], 'DefaultOption=', head[3],
          'CurrentMode=', head[4], 'CurrentOption=', head[5])
    cnt = head[1]
    for j in range(min(cnt, 20)):
        blk = raw[0x18 + j * 0x40:0x18 + (j + 1) * 0x40]
        name = blk[:32].split(b'\0', 1)[0].decode('utf-8', 'replace')
        carved, rem, flags = struct.unpack_from('<iii', blk, 32)
        print('  opt', j, repr(name), 'carvedGb=', carved, 'remainingGb=', rem, 'flags=', flags)


show_info('CURRENT')

if len(sys.argv) >= 4 and sys.argv[1] == 'set':
    mode = int(sys.argv[2])
    opt = int(sys.argv[3])
    set_fn = adl.ADL2_Adapter_GPUUMACarveoutX2_Set
    set_fn.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.c_int)]
    set_fn.restype = ctypes.c_int
    reboot = ctypes.c_int(-1)
    sr = set_fn(ctx, 0, mode, opt, ctypes.byref(reboot))
    print('SET mode=', mode, 'optionIndex=', opt, 'ret=', sr, 'rebootNeeded=', reboot.value & 0xff)
    show_info('AFTER')