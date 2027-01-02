/*
 * x3_watchdog.c - Independent 300 ms native C fail-safe watchdog for SendWay X3
 *
 * Runs as an independent ChibiOS thread outside the LispBM VM on STM32F4 VESC
 * controllers (mitigates vedderb/bldc#974 on Spintend Ubox where Shutdown_ubox
 * resets the regular VESC motor timeout every 10 ms).
 *
 * LispBM extension registered:
 *   (ext-wd-kick armed slave-id neutral) -> 0 (ok) | 1 (tripped)
 *
 *   armed    : 1 = Software-ADC active (monitor 300 ms heartbeat), 0 = disarmed
 *   slave-id : 0 = Single Motor, 1..254 = Dual Motor Slave CAN ID
 *   neutral  : 1 = throttle is zero (safe to clear tripped state), 0 = active
 */

#include "vesc_c_if.h"

HEADER

#define WD_TIMEOUT_S       0.30f
#define WD_POLL_MS         20
#define WD_BRAKE_CURRENT_A 10.0f
#define WD_MOVING_ERPM     50.0f

typedef struct {
	volatile systime_t last_kick;
	volatile uint8_t armed;
	volatile uint8_t tripped;
	volatile uint8_t clamped;
	volatile uint8_t slave_id;
	volatile float saved_imax;
	lib_thread thread;
} wd_state_t;

static lbm_value ext_wd_kick(lbm_value *args, lbm_uint argn) {
	if (argn != 3 ||
	    !VESC_IF->lbm_is_number(args[0]) ||
	    !VESC_IF->lbm_is_number(args[1]) ||
	    !VESC_IF->lbm_is_number(args[2])) {
		return VESC_IF->lbm_enc_sym_eerror;
	}

	wd_state_t *d = (wd_state_t *)ARG;
	if (!d) {
		return VESC_IF->lbm_enc_i(0);
	}

	int32_t armed   = VESC_IF->lbm_dec_as_i32(args[0]);
	int32_t slv     = VESC_IF->lbm_dec_as_i32(args[1]);
	int32_t neutral = VESC_IF->lbm_dec_as_i32(args[2]);

	d->last_kick = VESC_IF->system_time_ticks();
	d->slave_id  = (slv > 0 && slv < 255) ? (uint8_t)slv : 0;

	if (!armed) {
		d->armed   = 0;
		d->tripped = 0;
		if (d->clamped) {
			if (d->saved_imax > 0.0f) {
				VESC_IF->set_cfg_float(CFG_PARAM_l_current_max, d->saved_imax);
			}
			d->clamped = 0;
		}
	} else {
		d->armed = 1;
		// Only clear tripped state once safe neutral throttle condition is met
		if (d->tripped && neutral) {
			d->tripped = 0;
			if (d->clamped) {
				if (d->saved_imax > 0.0f) {
					VESC_IF->set_cfg_float(CFG_PARAM_l_current_max, d->saved_imax);
				}
				d->clamped = 0;
			}
		}
	}

	return VESC_IF->lbm_enc_i(d->tripped ? 1 : 0);
}

static void wd_thread(void *arg) {
	wd_state_t *d = (wd_state_t *)arg;

	while (!VESC_IF->should_terminate()) {
		if (d->armed) {
			float age = VESC_IF->ts_to_age_s(d->last_kick);
			if (age > WD_TIMEOUT_S) {
				d->tripped = 1;
			}
		}

		if (d->tripped) {
			if (!d->clamped) {
				float cur_max = VESC_IF->get_cfg_float(CFG_PARAM_l_current_max);
				if (cur_max > 0.0f) {
					d->saved_imax = cur_max;
				}
				VESC_IF->set_cfg_float(CFG_PARAM_l_current_max, 0.0f);
				d->clamped = 1;
			}
			float rpm = VESC_IF->mc_get_rpm();
			bool moving = (rpm > WD_MOVING_ERPM || rpm < -WD_MOVING_ERPM);
			uint8_t slv = d->slave_id;

			if (moving) {
				VESC_IF->mc_set_brake_current(WD_BRAKE_CURRENT_A);
				if (slv > 0) {
					VESC_IF->can_set_current_brake(slv, WD_BRAKE_CURRENT_A);
				}
			} else {
				VESC_IF->mc_set_current(0.0f);
				if (slv > 0) {
					VESC_IF->can_set_current(slv, 0.0f);
				}
			}
		}

		VESC_IF->sleep_ms(WD_POLL_MS);
	}
}

static void stop(void *arg) {
	wd_state_t *d = (wd_state_t *)arg;
	if (d) {
		if (d->armed || d->tripped) {
			VESC_IF->set_cfg_float(CFG_PARAM_l_current_max, 0.0f);
			VESC_IF->mc_set_current(0.0f);
			if (d->slave_id > 0) {
				VESC_IF->can_set_current(d->slave_id, 0.0f);
			}
		}
		VESC_IF->request_terminate(d->thread);
		VESC_IF->free(d);
	}
}

INIT_FUN(lib_info *info) {
	INIT_START

	wd_state_t *d = (wd_state_t *)VESC_IF->malloc(sizeof(wd_state_t));
	if (!d) {
		return false;
	}

	d->last_kick  = VESC_IF->system_time_ticks();
	d->armed      = 0;
	d->tripped    = 0;
	d->clamped    = 0;
	d->slave_id   = 0;
	d->saved_imax = 0.0f;

	info->stop_fun = stop;
	info->arg      = d;

	d->thread = VESC_IF->spawn(wd_thread, 512, "x3_wd", d);
	VESC_IF->lbm_add_extension("ext-wd-kick", ext_wd_kick);

	return true;
}
