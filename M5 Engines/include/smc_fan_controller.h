// ==============================================================================
// ❄️ SMC FAN & CLPC HIGH POWER CONTROLLER (smc_fan_controller.h)
// ==============================================================================
// Hardware Thermal Armor & Power Shield for Apple Silicon (M5 Pro)
// - Proactive 100% Max RPM Fan Override to keep SoC under 70°C.
// - IOPMAssertion High-Performance Shield to defer CLPC thermal throttling.
// ==============================================================================

#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Fan Control API
bool smc_is_fan_control_available(void);
bool smc_set_max_cooling(bool enable);
bool smc_get_cooling_status(void);
float smc_get_fan_rpm(int fan_index);
float smc_get_max_fan_rpm(int fan_index);

// CLPC / macOS Power Assertion API
bool clpc_set_high_power_shield(bool enable);
bool clpc_get_high_power_status(void);

#ifdef __cplusplus
}
#endif
