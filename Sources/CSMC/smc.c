#include "smc.h"

#include <IOKit/IOKitLib.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/*
 * AppleSMC user-client protocol. The offsets below are the long-standing
 * layout used by SMC tools for the AppleSMC IOKit interface; only the
 * read-only commands are issued.
 */
#define KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_BYTES 5
#define SMC_CMD_READ_KEYINFO 9

typedef struct {
    uint8_t major;
    uint8_t minor;
    uint8_t build;
    uint8_t reserved;
    uint16_t release;
} SMCVers;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCPLimit;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyInfo;

typedef struct {
    uint32_t key;
    SMCVers vers;
    SMCPLimit pLimitData;
    SMCKeyInfo keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCKeyData;

#define SMC_CACHE_CAPACITY 32

typedef struct {
    uint32_t key;
    SMCKeyInfo info;
} SMCCacheEntry;

struct SmcReader {
    io_connect_t conn;
    SMCCacheEntry cache[SMC_CACHE_CAPACITY];
    int cacheCount;
};

static uint32_t key_to_u32(const char *key)
{
    return ((uint32_t)(uint8_t)key[0] << 24) |
           ((uint32_t)(uint8_t)key[1] << 16) |
           ((uint32_t)(uint8_t)key[2] << 8) |
           (uint32_t)(uint8_t)key[3];
}

struct SmcReader *smc_open(void)
{
    io_service_t service = IOServiceGetMatchingService(
        kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service)
        return NULL;

    io_connect_t conn = 0;
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, &conn);
    IOObjectRelease(service);
    if (kr != KERN_SUCCESS || !conn)
        return NULL;

    struct SmcReader *reader = calloc(1, sizeof(*reader));
    if (!reader) {
        IOServiceClose(conn);
        return NULL;
    }
    reader->conn = conn;
    return reader;
}

void smc_close(struct SmcReader *reader)
{
    if (!reader)
        return;
    if (reader->conn)
        IOServiceClose(reader->conn);
    free(reader);
}

static kern_return_t smc_call(struct SmcReader *reader, SMCKeyData *in, SMCKeyData *out)
{
    size_t outSize = sizeof(*out);
    return IOConnectCallStructMethod(reader->conn, KERNEL_INDEX_SMC,
                                     in, sizeof(*in), out, &outSize);
}

/* Key metadata never changes at runtime, so cache it in memory only. */
static int get_key_info(struct SmcReader *reader, uint32_t key, SMCKeyInfo *info)
{
    for (int i = 0; i < reader->cacheCount; i++) {
        if (reader->cache[i].key == key) {
            *info = reader->cache[i].info;
            return SMC_OK;
        }
    }

    SMCKeyData in;
    SMCKeyData out;
    memset(&in, 0, sizeof(in));
    memset(&out, 0, sizeof(out));
    in.key = key;
    in.data8 = SMC_CMD_READ_KEYINFO;

    kern_return_t kr = smc_call(reader, &in, &out);
    if (kr != KERN_SUCCESS || out.result != 0)
        return SMC_ERR_KEY;
    if (out.keyInfo.dataSize == 0 || out.keyInfo.dataSize > sizeof(out.bytes))
        return SMC_ERR_KEY;

    *info = out.keyInfo;
    if (reader->cacheCount < SMC_CACHE_CAPACITY) {
        reader->cache[reader->cacheCount].key = key;
        reader->cache[reader->cacheCount].info = out.keyInfo;
        reader->cacheCount++;
    }
    return SMC_OK;
}

static int read_raw(struct SmcReader *reader, const char *key,
                    uint32_t expectedType, uint32_t expectedSize, uint8_t *buf)
{
    if (!reader || !key || !buf || strlen(key) != 4)
        return SMC_ERR_KEY;

    uint32_t keyCode = key_to_u32(key);
    SMCKeyInfo info;
    int status = get_key_info(reader, keyCode, &info);
    if (status != SMC_OK)
        return status;
    if (info.dataType != expectedType || info.dataSize != expectedSize)
        return SMC_ERR_TYPE;

    SMCKeyData in;
    SMCKeyData out;
    memset(&in, 0, sizeof(in));
    memset(&out, 0, sizeof(out));
    in.key = keyCode;
    in.data8 = SMC_CMD_READ_BYTES;
    in.keyInfo = info;

    kern_return_t kr = smc_call(reader, &in, &out);
    if (kr != KERN_SUCCESS || out.result != 0)
        return SMC_ERR_IO;
    memcpy(buf, out.bytes, expectedSize);
    return SMC_OK;
}

int smc_read_float(struct SmcReader *reader, const char *key, float *out)
{
    if (!out)
        return SMC_ERR_TYPE;
    uint8_t buf[4];
    int status = read_raw(reader, key, key_to_u32("flt "), 4, buf);
    if (status != SMC_OK)
        return status;

    float value = 0;
    memcpy(&value, buf, sizeof(value));
    if (!isfinite(value))
        return SMC_ERR_TYPE;
    *out = value;
    return SMC_OK;
}

int smc_read_u8(struct SmcReader *reader, const char *key, uint8_t *out)
{
    if (!out)
        return SMC_ERR_TYPE;
    uint8_t buf[1];
    int status = read_raw(reader, key, key_to_u32("ui8 "), 1, buf);
    if (status != SMC_OK)
        return status;
    *out = buf[0];
    return SMC_OK;
}

int smc_read_s16(struct SmcReader *reader, const char *key, int16_t *out)
{
    if (!out)
        return SMC_ERR_TYPE;
    uint8_t buf[2];
    int status = read_raw(reader, key, key_to_u32("si16"), 2, buf);
    if (status != SMC_OK)
        return status;
    uint16_t raw = (uint16_t)buf[0] | (uint16_t)((uint16_t)buf[1] << 8);
    *out = (int16_t)raw;
    return SMC_OK;
}

int smc_read_u16(struct SmcReader *reader, const char *key, uint16_t *out)
{
    if (!out)
        return SMC_ERR_TYPE;
    uint8_t buf[2];
    int status = read_raw(reader, key, key_to_u32("ui16"), 2, buf);
    if (status != SMC_OK)
        return status;
    *out = (uint16_t)buf[0] | (uint16_t)((uint16_t)buf[1] << 8);
    return SMC_OK;
}
