#ifndef SOC_SMC_H
#define SOC_SMC_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Minimal read-only AppleSMC client.
 *
 * Talks to the AppleSMC IOKit service directly (no root, no third-party
 * tools). Only key reads are implemented; nothing is written to the SMC.
 */

struct SmcReader;

/* Status codes returned by the functions below. */
#define SMC_OK 0
#define SMC_ERR_KEY (-3)
#define SMC_ERR_TYPE (-4)
#define SMC_ERR_IO (-2)

/* Opens the AppleSMC service. Returns NULL when it is unavailable. */
struct SmcReader *smc_open(void);

/* Closes the service and frees the reader. Safe to call with NULL. */
void smc_close(struct SmcReader *reader);

/*
 * Reads one 4-character SMC key.
 * Returns SMC_OK on success and writes the decoded value to *out; returns a
 * negative status code when the key is missing or its type does not match.
 *
 * Key types:
 *   flt  (float32, native/little-endian on Apple Silicon) -> smc_read_float
 *   ui8  (uint8)                                         -> smc_read_u8
 *   si16 (int16, native/little-endian)                   -> smc_read_s16
 *   ui16 (uint16, native/little-endian)                  -> smc_read_u16
 */
int smc_read_float(struct SmcReader *reader, const char *key, float *out);
int smc_read_u8(struct SmcReader *reader, const char *key, uint8_t *out);
int smc_read_s16(struct SmcReader *reader, const char *key, int16_t *out);
int smc_read_u16(struct SmcReader *reader, const char *key, uint16_t *out);

#ifdef __cplusplus
}
#endif

#endif /* SOC_SMC_H */
