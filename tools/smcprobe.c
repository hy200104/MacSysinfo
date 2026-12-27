#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <IOKit/IOKitLib.h>

#define KERNEL_INDEX_SMC 2
#define KOK KERN_SUCCESS
#define SMC_CMD_READ_BYTES 5
#define SMC_CMD_READ_INDEX 8
#define SMC_CMD_READ_KEYINFO 9

typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SMCVers;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { uint32_t dataSize, dataType; uint8_t dataAttributes; } SMCKeyInfo;
typedef struct {
    uint32_t key;
    SMCVers vers;
    SMCPLimit pLimitData;
    SMCKeyInfo keyInfo;
    uint8_t result, status, data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCKeyData;

static io_connect_t conn;
static kern_return_t smcCall(SMCKeyData *in, SMCKeyData *out) {
    size_t outSize = sizeof(SMCKeyData);
    return IOConnectCallStructMethod(conn, KERNEL_INDEX_SMC, in, sizeof(SMCKeyData), out, &outSize);
}
static uint32_t key4(const char *s) {
    return ((uint32_t)(uint8_t)s[0]<<24)|((uint32_t)(uint8_t)s[1]<<16)|((uint32_t)(uint8_t)s[2]<<8)|(uint8_t)s[3];
}
static void fourcc(uint32_t v, char *s) { s[0]=v>>24; s[1]=v>>16; s[2]=v>>8; s[3]=v; s[4]=0; }
static int readBytes(uint32_t key, SMCKeyInfo *ki, uint8_t *buf) {
    SMCKeyData in, out; memset(&in,0,sizeof in); memset(&out,0,sizeof out);
    in.key = key; in.data8 = SMC_CMD_READ_KEYINFO;
    kern_return_t kr = smcCall(&in,&out);
    if (kr != KOK || out.result != 0) return -1;
    *ki = out.keyInfo;
    memset(&in,0,sizeof in); memset(&out,0,sizeof out);
    in.key = key; in.data8 = SMC_CMD_READ_BYTES; in.keyInfo = *ki;
    kr = smcCall(&in,&out);
    if (kr != KOK || out.result != 0) return -2;
    memcpy(buf, out.bytes, 32);
    return 0;
}
int main(int argc, char **argv) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    printf("service=0x%x\n", svc);
    if (!svc) return 1;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &conn);
    printf("open kr=%d conn=0x%x\n", kr, conn);
    if (kr != KOK) return 1;
    uint32_t count = 0; SMCKeyInfo ki; uint8_t buf[32];
    if (readBytes(key4("#KEY"), &ki, buf) != 0) { printf("cannot read #KEY\n"); return 1; }
    printf("#KEY type=%.4s size=%u bytes=%02x %02x %02x %02x\n", (char*)&ki.dataType, ki.dataSize, buf[0],buf[1],buf[2],buf[3]);
    // ui32 little endian on Apple Silicon
    count = buf[0] | (buf[1]<<8) | (buf[2]<<16) | (buf[3]<<24);
    if (count == 0 || count > 100000) count = (buf[0]<<24)|(buf[1]<<16)|(buf[2]<<8)|buf[3];
    printf("count=%u\n", count);
    for (uint32_t i = 0; i < count; i++) {
        SMCKeyData in, out; memset(&in,0,sizeof in); memset(&out,0,sizeof out);
        in.data8 = SMC_CMD_READ_INDEX; in.data32 = i;
        kr = smcCall(&in,&out);
        if (kr != KOK || out.result != 0) { printf("index %u failed kr=%d res=%d\n", i, kr, out.result); continue; }
        char k[5]; fourcc(out.key, k);
        if (readBytes(out.key, &ki, buf) != 0) continue;
        char t[5]; memcpy(t, &ki.dataType, 4); t[4]=0;
        if (argc > 1) {
            int show = 0;
            for (int a=1;a<argc;a++) if (strstr(k, argv[a])) show = 1;
            if (!show) continue;
        }
        printf("%s type=%s size=%u data=", k, t, ki.dataSize);
        for (uint32_t j=0;j<ki.dataSize && j<32;j++) printf("%02x", buf[j]);
        if (ki.dataType == key4("flt ")) { float f; memcpy(&f, buf, 4); printf("  flt=%.3f", f); }
        if (ki.dataType == key4("sp78")) { printf("  sp78=%.3f", (int16_t)((buf[0]<<8)|buf[1])/256.0); }
        if (ki.dataType == key4("fpe2")) { printf("  fpe2=%.3f", ((buf[0]<<8)|buf[1])/4.0); }
        printf("\n");
    }
    return 0;
}
