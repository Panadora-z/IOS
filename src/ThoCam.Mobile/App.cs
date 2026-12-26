using ThoCam.Mobile.Services;

namespace ThoCam.Mobile;

public sealed class App : Application
{
    public static MobileServices Services { get; private set; } = null!;

    public App()
    {
        UserAppTheme = AppTheme.Dark;
        Services = new MobileServices();
    }

    protected override Window CreateWindow(IActivationState? activationState) =>
        new(new AppShell());
}
