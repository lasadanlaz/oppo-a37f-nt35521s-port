// SPDX-License-Identifier: GPL-2.0-only
// OPPO A37 (15399) Truly NT35521S 720p video panel driver.
// Based on the msm8916-generated panel-wingtech-boe-nt35521s template.
// Init/off sequences decoded from downstream DT node
// qcom,mdss_dsi_oppo15399truly_nt35521s_720p_video extracted from a real
// unit via /proc/device-tree (see panel-downstream-props.txt).
// UNTESTED on hardware - first porting iteration.
// Copyright (c) 2024 FIXME
// Generated with linux-mdss-dsi-panel-driver-generator from vendor device tree:
//   Copyright (c) 2013, The Linux Foundation. All rights reserved. (FIXME)

#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/regulator/consumer.h>

#include <drm/drm_mipi_dsi.h>
#include <drm/drm_modes.h>
#include <drm/drm_panel.h>
#include <drm/drm_probe_helper.h>

struct oppo_a37_nt35521s {
	struct drm_panel panel;
	struct mipi_dsi_device *dsi;
	struct regulator *supply;
	struct gpio_desc *reset_gpio;
};

static inline struct oppo_a37_nt35521s *to_oppo_a37_nt35521s(struct drm_panel *panel)
{
	return container_of(panel, struct oppo_a37_nt35521s, panel);
}

static void oppo_a37_nt35521s_reset(struct oppo_a37_nt35521s *ctx)
{
	gpiod_set_value_cansleep(ctx->reset_gpio, 0);
	usleep_range(5000, 6000);
	gpiod_set_value_cansleep(ctx->reset_gpio, 1);
	usleep_range(10000, 11000);
	gpiod_set_value_cansleep(ctx->reset_gpio, 0);
	msleep(30);
}

static int oppo_a37_nt35521s_on(struct oppo_a37_nt35521s *ctx)
{
	struct mipi_dsi_device *dsi = ctx->dsi;
	int ret;

	dsi->mode_flags |= MIPI_DSI_MODE_LPM;

	/* qcom,mdss-dsi-init-delay-us = 50000 downstream */
	msleep(50);

	mipi_dsi_generic_write_seq(dsi, 0xf0, 0x55, 0xaa, 0x52, 0x08, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xb1, 0x68, 0x21);
	mipi_dsi_generic_write_seq(dsi, 0xb6, 0x01);
	mipi_dsi_generic_write_seq(dsi, 0xb8, 0x01, 0x02, 0x08, 0x02);
	mipi_dsi_generic_write_seq(dsi, 0xbb, 0x11, 0x11);
	mipi_dsi_generic_write_seq(dsi, 0xbc, 0x00, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xf0, 0x55, 0xaa, 0x52, 0x08, 0x01);
	mipi_dsi_generic_write_seq(dsi, 0xb0, 0x0f, 0x0f);
	mipi_dsi_generic_write_seq(dsi, 0xb1, 0x0f, 0x0f);
	mipi_dsi_generic_write_seq(dsi, 0xb3, 0x28, 0x28);
	mipi_dsi_generic_write_seq(dsi, 0xb4, 0x19, 0x19);
	mipi_dsi_generic_write_seq(dsi, 0xb5, 0x05, 0x05);
	mipi_dsi_generic_write_seq(dsi, 0xb9, 0x44, 0x44);
	mipi_dsi_generic_write_seq(dsi, 0xba, 0x24, 0x24);
	mipi_dsi_generic_write_seq(dsi, 0xbc, 0x88, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xbd, 0x88, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xbe, 0x44);
	mipi_dsi_generic_write_seq(dsi, 0xc0, 0x0c);
	mipi_dsi_generic_write_seq(dsi, 0xca, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xf0, 0x55, 0xaa, 0x52, 0x08, 0x02);
	mipi_dsi_generic_write_seq(dsi, 0xee, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xb0, 0x00, 0x95, 0x00, 0xaa, 0x00, 0xc8, 0x00, 0xe0, 0x00, 0xf5, 0x01, 0x17, 0x01, 0x31, 0x01, 0x60);
	mipi_dsi_generic_write_seq(dsi, 0xb1, 0x01, 0x84, 0x01, 0xba, 0x01, 0xe4, 0x02, 0x23, 0x02, 0x52, 0x02, 0x53, 0x02, 0x85, 0x02, 0xbe);
	mipi_dsi_generic_write_seq(dsi, 0xb2, 0x02, 0xde, 0x03, 0x0e, 0x03, 0x2e, 0x03, 0x52, 0x03, 0x70, 0x03, 0x91, 0x03, 0xa1, 0x03, 0xb3);
	mipi_dsi_generic_write_seq(dsi, 0xb3, 0x03, 0xc5, 0x03, 0xd8);
	mipi_dsi_generic_write_seq(dsi, 0xb4, 0x00, 0x95, 0x00, 0xaa, 0x00, 0xc8, 0x00, 0xe0, 0x00, 0xf5, 0x01, 0x17, 0x01, 0x31, 0x01, 0x60);
	mipi_dsi_generic_write_seq(dsi, 0xb5, 0x01, 0x84, 0x01, 0xba, 0x01, 0xe4, 0x02, 0x23, 0x02, 0x52, 0x02, 0x53, 0x02, 0x85, 0x02, 0xbe);
	mipi_dsi_generic_write_seq(dsi, 0xb6, 0x02, 0xde, 0x03, 0x0e, 0x03, 0x2e, 0x03, 0x52, 0x03, 0x70, 0x03, 0x91, 0x03, 0xa1, 0x03, 0xb3);
	mipi_dsi_generic_write_seq(dsi, 0xb7, 0x03, 0xc5, 0x03, 0xd8);
	mipi_dsi_generic_write_seq(dsi, 0xb8, 0x00, 0x95, 0x00, 0xaa, 0x00, 0xc8, 0x00, 0xe0, 0x00, 0xf5, 0x01, 0x17, 0x01, 0x31, 0x01, 0x60);
	mipi_dsi_generic_write_seq(dsi, 0xb9, 0x01, 0x84, 0x01, 0xba, 0x01, 0xe4, 0x02, 0x23, 0x02, 0x52, 0x02, 0x53, 0x02, 0x85, 0x02, 0xbe);
	mipi_dsi_generic_write_seq(dsi, 0xba, 0x02, 0xde, 0x03, 0x0e, 0x03, 0x2e, 0x03, 0x52, 0x03, 0x70, 0x03, 0x91, 0x03, 0xa1, 0x03, 0xb3);
	mipi_dsi_generic_write_seq(dsi, 0xbb, 0x03, 0xc5, 0x03, 0xd8);
	mipi_dsi_generic_write_seq(dsi, 0xbc, 0x00, 0x45, 0x00, 0x5b, 0x00, 0x7a, 0x00, 0x94, 0x00, 0xaa, 0x00, 0xcf, 0x00, 0xeb, 0x01, 0x1f);
	mipi_dsi_generic_write_seq(dsi, 0xbd, 0x01, 0x48, 0x01, 0x88, 0x01, 0xbc, 0x02, 0x0f, 0x02, 0x51, 0x02, 0x53, 0x02, 0x85, 0x02, 0xbe);
	mipi_dsi_generic_write_seq(dsi, 0xbe, 0x02, 0xde, 0x03, 0x0e, 0x03, 0x2e, 0x03, 0x52, 0x03, 0x70, 0x03, 0x91, 0x03, 0xa1, 0x03, 0xb3);
	mipi_dsi_generic_write_seq(dsi, 0xbf, 0x03, 0xc5, 0x03, 0xfc);
	mipi_dsi_generic_write_seq(dsi, 0xc0, 0x00, 0x45, 0x00, 0x5b, 0x00, 0x7a, 0x00, 0x94, 0x00, 0xaa, 0x00, 0xcf, 0x00, 0xeb, 0x01, 0x1f);
	mipi_dsi_generic_write_seq(dsi, 0xc1, 0x01, 0x48, 0x01, 0x88, 0x01, 0xbc, 0x02, 0x0f, 0x02, 0x51, 0x02, 0x53, 0x02, 0x85, 0x02, 0xbe);
	mipi_dsi_generic_write_seq(dsi, 0xc2, 0x02, 0xde, 0x03, 0x0e, 0x03, 0x2e, 0x03, 0x52, 0x03, 0x70, 0x03, 0x91, 0x03, 0xa1, 0x03, 0xb3);
	mipi_dsi_generic_write_seq(dsi, 0xc3, 0x03, 0xc5, 0x03, 0xfc);
	mipi_dsi_generic_write_seq(dsi, 0xc4, 0x00, 0x45, 0x00, 0x5b, 0x00, 0x7a, 0x00, 0x94, 0x00, 0xaa, 0x00, 0xcf, 0x00, 0xeb, 0x01, 0x1f);
	mipi_dsi_generic_write_seq(dsi, 0xc5, 0x01, 0x48, 0x01, 0x88, 0x01, 0xbc, 0x02, 0x0f, 0x02, 0x51, 0x02, 0x53, 0x02, 0x85, 0x02, 0xbe);
	mipi_dsi_generic_write_seq(dsi, 0xc6, 0x02, 0xde, 0x03, 0x0e, 0x03, 0x2e, 0x03, 0x52, 0x03, 0x70, 0x03, 0x91, 0x03, 0xa1, 0x03, 0xb3);
	mipi_dsi_generic_write_seq(dsi, 0xc7, 0x03, 0xc5, 0x03, 0xfc);
	mipi_dsi_generic_write_seq(dsi, 0xf0, 0x55, 0xaa, 0x52, 0x08, 0x03);
	mipi_dsi_generic_write_seq(dsi, 0xb0, 0x20, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xb1, 0x20, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xb2, 0x04, 0x00, 0x52, 0x01, 0x51);
	mipi_dsi_generic_write_seq(dsi, 0xb3, 0x04, 0x00, 0x52, 0x01, 0x51);
	mipi_dsi_generic_write_seq(dsi, 0xb6, 0x04, 0x00, 0x52, 0x01, 0x51);
	mipi_dsi_generic_write_seq(dsi, 0xb7, 0x04, 0x00, 0x52, 0x01, 0x51);
	mipi_dsi_generic_write_seq(dsi, 0xba, 0x44, 0x00, 0x60, 0x01, 0x72);
	mipi_dsi_generic_write_seq(dsi, 0xbb, 0x44, 0x00, 0x60, 0x01, 0x72);
	mipi_dsi_generic_write_seq(dsi, 0xbc, 0x53, 0x00, 0x03, 0x00, 0x48);
	mipi_dsi_generic_write_seq(dsi, 0xbd, 0x53, 0x00, 0x03, 0x00, 0x48);
	mipi_dsi_generic_write_seq(dsi, 0xc4, 0x40);
	mipi_dsi_generic_write_seq(dsi, 0xc5, 0x40);
	mipi_dsi_generic_write_seq(dsi, 0xf0, 0x55, 0xaa, 0x52, 0x08, 0x05);
	mipi_dsi_generic_write_seq(dsi, 0xb0, 0x17, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xb8, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xbd, 0x0f, 0x03, 0x03, 0x00, 0x03);
	mipi_dsi_generic_write_seq(dsi, 0xb1, 0x17, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xb9, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xb2, 0x17, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xba, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xb3, 0x17, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xbb, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xb4, 0x17, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xb5, 0x17, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xb6, 0x17, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xb7, 0x17, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xbc, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xe5, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xe6, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xe7, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xe8, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xe9, 0x0a);
	mipi_dsi_generic_write_seq(dsi, 0xea, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xeb, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xec, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xed, 0x30);
	mipi_dsi_generic_write_seq(dsi, 0xc0, 0x07);
	mipi_dsi_generic_write_seq(dsi, 0xc1, 0x05);
	mipi_dsi_generic_write_seq(dsi, 0xc4, 0x82);
	mipi_dsi_generic_write_seq(dsi, 0xc5, 0x80);
	mipi_dsi_generic_write_seq(dsi, 0xc8, 0x03, 0x20);
	mipi_dsi_generic_write_seq(dsi, 0xc9, 0x01, 0x21);
	mipi_dsi_generic_write_seq(dsi, 0xca, 0x03, 0x20);
	mipi_dsi_generic_write_seq(dsi, 0xcb, 0x07, 0x20);
	mipi_dsi_generic_write_seq(dsi, 0xd1, 0x03, 0x05, 0x00, 0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xd2, 0x03, 0x05, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xd3, 0x03, 0x05, 0x04, 0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xd4, 0x03, 0x05, 0x04, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xf0, 0x55, 0xaa, 0x52, 0x08, 0x06);
	mipi_dsi_generic_write_seq(dsi, 0xb0, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xb1, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xb2, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xb3, 0x2e, 0x09);
	mipi_dsi_generic_write_seq(dsi, 0xb4, 0x0b, 0x23);
	mipi_dsi_generic_write_seq(dsi, 0xb5, 0x1d, 0x1f);
	mipi_dsi_generic_write_seq(dsi, 0xb6, 0x11, 0x17);
	mipi_dsi_generic_write_seq(dsi, 0xb7, 0x13, 0x19);
	mipi_dsi_generic_write_seq(dsi, 0xb8, 0x01, 0x03);
	mipi_dsi_generic_write_seq(dsi, 0xb9, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xba, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xbb, 0x02, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xbc, 0x18, 0x12);
	mipi_dsi_generic_write_seq(dsi, 0xbd, 0x16, 0x10);
	mipi_dsi_generic_write_seq(dsi, 0xbe, 0x1e, 0x1c);
	mipi_dsi_generic_write_seq(dsi, 0xbf, 0x22, 0x0a);
	mipi_dsi_generic_write_seq(dsi, 0xc0, 0x08, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xc1, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xc2, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xc3, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xe5, 0x25, 0x24);
	mipi_dsi_generic_write_seq(dsi, 0xc4, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xc5, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xc6, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xc7, 0x2e, 0x02);
	mipi_dsi_generic_write_seq(dsi, 0xc8, 0x00, 0x24);
	mipi_dsi_generic_write_seq(dsi, 0xc9, 0x1e, 0x1c);
	mipi_dsi_generic_write_seq(dsi, 0xca, 0x18, 0x12);
	mipi_dsi_generic_write_seq(dsi, 0xcb, 0x16, 0x10);
	mipi_dsi_generic_write_seq(dsi, 0xcc, 0x0a, 0x08);
	mipi_dsi_generic_write_seq(dsi, 0xcd, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xce, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xcf, 0x09, 0x0b);
	mipi_dsi_generic_write_seq(dsi, 0xd0, 0x11, 0x17);
	mipi_dsi_generic_write_seq(dsi, 0xd1, 0x13, 0x19);
	mipi_dsi_generic_write_seq(dsi, 0xd2, 0x1d, 0x1f);
	mipi_dsi_generic_write_seq(dsi, 0xd3, 0x25, 0x01);
	mipi_dsi_generic_write_seq(dsi, 0xd4, 0x03, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xd5, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xd6, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xd7, 0x2e, 0x2e);
	mipi_dsi_generic_write_seq(dsi, 0xe6, 0x22, 0x23);
	mipi_dsi_generic_write_seq(dsi, 0xd8, 0x00, 0x00, 0x00, 0x00, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xd9, 0x00, 0x00, 0x00, 0x00, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xe7, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0x51, 0xff);
	mipi_dsi_generic_write_seq(dsi, 0x53, 0x2c);
	mipi_dsi_generic_write_seq(dsi, 0x55, 0x01);
	mipi_dsi_generic_write_seq(dsi, 0xff, 0xaa, 0x55, 0x25, 0x01);
	mipi_dsi_generic_write_seq(dsi, 0x6f, 0x16);
	mipi_dsi_generic_write_seq(dsi, 0xf7, 0x10);
	mipi_dsi_generic_write_seq(dsi, 0xff, 0xaa, 0x55, 0x25, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xff, 0x55, 0xaa, 0x52, 0x08, 0x04);
	mipi_dsi_generic_write_seq(dsi, 0xc2, 0x80, 0x60, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xff, 0x55, 0xaa, 0x52, 0x08, 0x00);
	mipi_dsi_generic_write_seq(dsi, 0xc8, 0x80);
	ret = mipi_dsi_dcs_exit_sleep_mode(dsi);
	if (ret < 0)
		return ret;
	msleep(200);
	ret = mipi_dsi_dcs_set_display_on(dsi);
	if (ret < 0)
		return ret;
	msleep(120);

	return 0;
}

static int oppo_a37_nt35521s_off(struct oppo_a37_nt35521s *ctx)
{
	struct mipi_dsi_device *dsi = ctx->dsi;
	struct device *dev = &dsi->dev;
	int ret;

	dsi->mode_flags &= ~MIPI_DSI_MODE_LPM;

	ret = mipi_dsi_dcs_set_display_off(dsi);
	if (ret < 0) {
		dev_err(dev, "Failed to set display off: %d\n", ret);
		return ret;
	}

	msleep(50);

	ret = mipi_dsi_dcs_enter_sleep_mode(dsi);
	if (ret < 0) {
		dev_err(dev, "Failed to enter sleep mode: %d\n", ret);
		return ret;
	}
	msleep(120);

	return 0;
}

static int oppo_a37_nt35521s_prepare(struct drm_panel *panel)
{
	struct oppo_a37_nt35521s *ctx = to_oppo_a37_nt35521s(panel);
	struct device *dev = &ctx->dsi->dev;
	int ret;

	ret = regulator_enable(ctx->supply);
	if (ret < 0) {
		dev_err(dev, "Failed to enable regulator: %d\n", ret);
		return ret;
	}

	oppo_a37_nt35521s_reset(ctx);

	ret = oppo_a37_nt35521s_on(ctx);
	if (ret < 0) {
		dev_err(dev, "Failed to initialize panel: %d\n", ret);
		gpiod_set_value_cansleep(ctx->reset_gpio, 1);
		regulator_disable(ctx->supply);
		return ret;
	}

	return 0;
}

static int oppo_a37_nt35521s_unprepare(struct drm_panel *panel)
{
	struct oppo_a37_nt35521s *ctx = to_oppo_a37_nt35521s(panel);
	struct device *dev = &ctx->dsi->dev;
	int ret;

	ret = oppo_a37_nt35521s_off(ctx);
	if (ret < 0)
		dev_err(dev, "Failed to un-initialize panel: %d\n", ret);

	gpiod_set_value_cansleep(ctx->reset_gpio, 1);
	regulator_disable(ctx->supply);

	return 0;
}

static const struct drm_display_mode oppo_a37_nt35521s_mode = {
	.clock = (720 + 240 + 8 + 230) * (1280 + 26 + 8 + 26) * 60 / 1000,
	.hdisplay = 720,
	.hsync_start = 720 + 240,
	.hsync_end = 720 + 240 + 8,
	.htotal = 720 + 240 + 8 + 230,
	.vdisplay = 1280,
	.vsync_start = 1280 + 26,
	.vsync_end = 1280 + 26 + 8,
	.vtotal = 1280 + 26 + 8 + 26,
	.width_mm = 62,
	.height_mm = 110,
	.type = DRM_MODE_TYPE_DRIVER,
};

static int oppo_a37_nt35521s_get_modes(struct drm_panel *panel,
			      struct drm_connector *connector)
{
	return drm_connector_helper_get_modes_fixed(connector, &oppo_a37_nt35521s_mode);
}

static const struct drm_panel_funcs oppo_a37_nt35521s_panel_funcs = {
	.prepare = oppo_a37_nt35521s_prepare,
	.unprepare = oppo_a37_nt35521s_unprepare,
	.get_modes = oppo_a37_nt35521s_get_modes,
};

static int oppo_a37_nt35521s_probe(struct mipi_dsi_device *dsi)
{
	struct device *dev = &dsi->dev;
	struct oppo_a37_nt35521s *ctx;
	int ret;

	ctx = devm_kzalloc(dev, sizeof(*ctx), GFP_KERNEL);
	if (!ctx)
		return -ENOMEM;

	ctx->supply = devm_regulator_get(dev, "power");
	if (IS_ERR(ctx->supply))
		return dev_err_probe(dev, PTR_ERR(ctx->supply),
				     "Failed to get power regulator\n");

	ctx->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(ctx->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ctx->reset_gpio),
				     "Failed to get reset-gpios\n");

	ctx->dsi = dsi;
	mipi_dsi_set_drvdata(dsi, ctx);

	dsi->lanes = 4;
	dsi->format = MIPI_DSI_FMT_RGB888;
	dsi->mode_flags = MIPI_DSI_MODE_VIDEO | MIPI_DSI_MODE_VIDEO_HSE |
			  MIPI_DSI_MODE_NO_EOT_PACKET |
			  MIPI_DSI_CLOCK_NON_CONTINUOUS;

	drm_panel_init(&ctx->panel, dev, &oppo_a37_nt35521s_panel_funcs,
		       DRM_MODE_CONNECTOR_DSI);
	ctx->panel.prepare_prev_first = true;

	ret = drm_panel_of_backlight(&ctx->panel);
	if (ret)
		return dev_err_probe(dev, ret, "Failed to get backlight\n");

	drm_panel_add(&ctx->panel);

	ret = mipi_dsi_attach(dsi);
	if (ret < 0) {
		drm_panel_remove(&ctx->panel);
		return dev_err_probe(dev, ret, "Failed to attach to DSI host\n");
	}

	return 0;
}

static void oppo_a37_nt35521s_remove(struct mipi_dsi_device *dsi)
{
	struct oppo_a37_nt35521s *ctx = mipi_dsi_get_drvdata(dsi);
	int ret;

	ret = mipi_dsi_detach(dsi);
	if (ret < 0)
		dev_err(&dsi->dev, "Failed to detach from DSI host: %d\n", ret);

	drm_panel_remove(&ctx->panel);
}

static const struct of_device_id oppo_a37_nt35521s_of_match[] = {
	{ .compatible = "oppo,a37-truly-nt35521s" },
	{ /* sentinel */ }
};
MODULE_DEVICE_TABLE(of, oppo_a37_nt35521s_of_match);

static struct mipi_dsi_driver oppo_a37_nt35521s_driver = {
	.probe = oppo_a37_nt35521s_probe,
	.remove = oppo_a37_nt35521s_remove,
	.driver = {
		.name = "panel-oppo-a37-truly-nt35521s",
		.of_match_table = oppo_a37_nt35521s_of_match,
	},
};
module_mipi_dsi_driver(oppo_a37_nt35521s_driver);

MODULE_AUTHOR("OPPO A37 NT35521S port (generated from downstream DT extracted via adb root)");
MODULE_DESCRIPTION("DRM driver for OPPO A37 Truly NT35521S 720p video panel");
MODULE_LICENSE("GPL");
