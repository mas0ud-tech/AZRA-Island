
static void AZRAUpdateBattery(void) {

    UIDevice *device = UIDevice.currentDevice;

    CGFloat level = device.batteryLevel;

    if (level < 0.0) {
        azraBatteryPercent = -1;
    } else {
        azraBatteryPercent = (NSInteger)round(level * 100.0);
    }

    UIDeviceBatteryState state = device.batteryState;

    azraIsCharging =
        (state == UIDeviceBatteryStateCharging ||
         state == UIDeviceBatteryStateFull);

    if (!azraLabel || azraIsPlaying) return;

    // Idle: keep the center completely empty.
    if (!azraExpanded) {
        azraLabel.text = @"";
        azraLabel.numberOfLines = 1;
        return;
    }

    // Expanded: show battery information.
    NSString *batteryText =
        azraBatteryPercent >= 0
        ? [NSString stringWithFormat:@"%ld%%",
           (long)azraBatteryPercent]
        : @"Unknown";

    if (state == UIDeviceBatteryStateFull) {
        azraLabel.text =
            [NSString stringWithFormat:@"FULL  •  %@",
             batteryText];
    }
    else if (azraIsCharging) {
        azraLabel.text =
            [NSString stringWithFormat:@"⚡ CHARGING  •  %@",
             batteryText];
    }
    else {
        azraLabel.text =
            [NSString stringWithFormat:@"BATTERY  •  %@",
             batteryText];
    }

    azraLabel.numberOfLines = 1;
    azraLabel.font =
        [UIFont systemFontOfSize:11.0
                          weight:UIFontWeightSemibold];
}
