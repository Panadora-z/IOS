using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Storage;

namespace ThoCam.App.Controls;

public enum FloorplanToolMode
{
    SelectOrDrag,
    AddCamera,
    SketchWall,
    PlaceRecorder
}

public sealed class FloorplanCanvasControl : FrameworkElement
{
    private FloorPlan? _floor;
    private List<CameraPin> _pins = [];
    private BitmapImage? _bgImage;
    private CameraPin? _draggingPin;
    private Point? _sketchStart;
    private Point? _sketchCurrent;

    public FloorplanToolMode ToolMode { get; set; } = FloorplanToolMode.SelectOrDrag;
    public CameraPin? SelectedPin { get; private set; }

    public event Action? FloorChanged;
    public event Action<CameraPin?>? SelectedPinChanged;

    public FloorplanCanvasControl()
    {
        ClipToBounds = true;
    }

    public void Bind(FloorPlan floor, List<CameraPin> allPins)
    {
        _floor = floor;
        _pins = allPins;
        SelectedPin = null;
        LoadBackgroundImage(floor.ImagePath);
        InvalidateVisual();
    }

    public void RefreshVisual() => InvalidateVisual();

    private void LoadBackgroundImage(string? path)
    {
        _bgImage = null;
        if (!BackupMergeService.IsSafeLocalFilePath(path) || !System.IO.File.Exists(path)) return;
        try
        {
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.UriSource = new Uri(path, UriKind.Absolute);
            bmp.EndInit();
            bmp.Freeze();
            _bgImage = bmp;
        }
        catch { }
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        base.OnMouseLeftButtonDown(e);
        if (_floor is null || ActualWidth < 10 || ActualHeight < 10) return;

        var pos = e.GetPosition(this);
        double nx = Math.Clamp(pos.X / ActualWidth, 0.02, 0.98);
        double ny = Math.Clamp(pos.Y / ActualHeight, 0.02, 0.98);

        if (ToolMode == FloorplanToolMode.AddCamera)
        {
            _floor.LastSeq++;
            var pin = new CameraPin
            {
                FloorId = _floor.Id,
                Label = $"CAM-{_floor.LastSeq:D2}",
                NormX = nx,
                NormY = ny,
                AngleDeg = 0,
                FovDeg = 90,
                RangeMeters = 10
            };
            _pins.Add(pin);
            SelectedPin = pin;
            SelectedPinChanged?.Invoke(pin);
            FloorChanged?.Invoke();
            InvalidateVisual();
            return;
        }

        if (ToolMode == FloorplanToolMode.PlaceRecorder)
        {
            _floor.RecorderDx = nx;
            _floor.RecorderDy = ny;
            FloorChanged?.Invoke();
            InvalidateVisual();
            return;
        }

        if (ToolMode == FloorplanToolMode.SketchWall)
        {
            _sketchStart = new Point(nx, ny);
            _sketchCurrent = _sketchStart;
            CaptureMouse();
            InvalidateVisual();
            return;
        }

        // Select or drag existing pin
        CameraPin? hit = _pins
            .Where(p => p.FloorId == _floor.Id)
            .FirstOrDefault(p =>
            {
                double dx = p.NormX * ActualWidth - pos.X;
                double dy = p.NormY * ActualHeight - pos.Y;
                return dx * dx + dy * dy <= 225;
            });

        SelectedPin = hit;
        _draggingPin = hit;
        if (hit is not null) CaptureMouse();
        SelectedPinChanged?.Invoke(hit);
        InvalidateVisual();
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (_floor is null || ActualWidth < 10 || ActualHeight < 10) return;
        var pos = e.GetPosition(this);
        double nx = Math.Clamp(pos.X / ActualWidth, 0.02, 0.98);
        double ny = Math.Clamp(pos.Y / ActualHeight, 0.02, 0.98);

        if (_draggingPin is not null && e.LeftButton == MouseButtonState.Pressed)
        {
            _draggingPin.NormX = nx;
            _draggingPin.NormY = ny;
            FloorChanged?.Invoke();
            InvalidateVisual();
        }
        else if (_sketchStart.HasValue && e.LeftButton == MouseButtonState.Pressed)
        {
            _sketchCurrent = new Point(nx, ny);
            InvalidateVisual();
        }
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        base.OnMouseLeftButtonUp(e);
        if (_floor is not null && _sketchStart.HasValue && _sketchCurrent.HasValue)
        {
            _floor.Sketch.Add(new SketchSegment
            {
                X1 = _sketchStart.Value.X,
                Y1 = _sketchStart.Value.Y,
                X2 = _sketchCurrent.Value.X,
                Y2 = _sketchCurrent.Value.Y
            });
            FloorChanged?.Invoke();
        }
        _draggingPin = null;
        _sketchStart = null;
        _sketchCurrent = null;
        ReleaseMouseCapture();
        InvalidateVisual();
    }

    protected override void OnRender(DrawingContext dc)
    {
        base.OnRender(dc);
        double w = ActualWidth, h = ActualHeight;
        if (w <= 0 || h <= 0) return;

        dc.DrawRectangle(new SolidColorBrush(Color.FromRgb(11, 20, 36)), null, new Rect(0, 0, w, h));

        // Subtle engineering grid
        var gridPen = new Pen(new SolidColorBrush(Color.FromArgb(35, 148, 163, 184)), 1);
        for (double x = 0; x < w; x += 36) dc.DrawLine(gridPen, new Point(x, 0), new Point(x, h));
        for (double y = 0; y < h; y += 36) dc.DrawLine(gridPen, new Point(0, y), new Point(w, y));

        if (_bgImage is not null)
            dc.DrawImage(_bgImage, new Rect(0, 0, w, h));

        if (_floor is null) return;

        // Sketch walls
        var wallPen = new Pen(new SolidColorBrush(Color.FromRgb(226, 232, 240)), 2.5);
        foreach (var seg in _floor.Sketch)
            dc.DrawLine(wallPen, new Point(seg.X1 * w, seg.Y1 * h), new Point(seg.X2 * w, seg.Y2 * h));

        if (_sketchStart.HasValue && _sketchCurrent.HasValue)
        {
            var previewPen = new Pen(new SolidColorBrush(Color.FromRgb(56, 189, 248)), 2) { DashStyle = DashStyles.Dash };
            dc.DrawLine(previewPen,
                new Point(_sketchStart.Value.X * w, _sketchStart.Value.Y * h),
                new Point(_sketchCurrent.Value.X * w, _sketchCurrent.Value.Y * h));
        }

        // Recorder marker
        double rx = (_floor.RecorderDx ?? 0.1) * w;
        double ry = (_floor.RecorderDy ?? 0.1) * h;
        dc.DrawRoundedRectangle(new SolidColorBrush(Color.FromRgb(245, 158, 11)), new Pen(Brushes.White, 1.5),
            new Rect(rx - 14, ry - 10, 28, 20), 4, 4);
        DrawLabel(dc, "NVR", rx - 11, ry - 6, Brushes.Black, 9);

        // Camera pins + FOV cones + cable lines to NVR
        double pxPerMeter = _floor.PlanWidthMeters > 0 ? w / _floor.PlanWidthMeters : 20;
        var cablePen = new Pen(new SolidColorBrush(Color.FromArgb(110, 245, 158, 11)), 1.2) { DashStyle = DashStyles.Dot };

        foreach (var pin in _pins.Where(p => p.FloorId == _floor.Id))
        {
            double px = pin.NormX * w;
            double py = pin.NormY * h;

            // Manhattan cable route visual
            dc.DrawLine(cablePen, new Point(rx, ry), new Point(px, ry));
            dc.DrawLine(cablePen, new Point(px, ry), new Point(px, py));

            // FOV cone
            double radius = Math.Clamp(pin.RangeMeters * pxPerMeter, 25, Math.Max(w, h) * 0.6);
            double halfFov = pin.FovDeg / 2.0;
            double a1 = (pin.AngleDeg - halfFov) * Math.PI / 180.0;
            double a2 = (pin.AngleDeg + halfFov) * Math.PI / 180.0;

            var p1 = new Point(px + Math.Cos(a1) * radius, py + Math.Sin(a1) * radius);
            var p2 = new Point(px + Math.Cos(a2) * radius, py + Math.Sin(a2) * radius);
            var cone = new StreamGeometry();
            using (var ctx = cone.Open())
            {
                ctx.BeginFigure(new Point(px, py), true, true);
                ctx.LineTo(p1, true, false);
                ctx.ArcTo(p2, new Size(radius, radius), 0, pin.FovDeg > 180, SweepDirection.Clockwise, true, false);
            }
            cone.Freeze();

            bool sel = pin == SelectedPin;
            dc.DrawGeometry(
                new SolidColorBrush(sel ? Color.FromArgb(95, 56, 189, 248) : Color.FromArgb(55, 34, 197, 94)),
                new Pen(new SolidColorBrush(sel ? Color.FromRgb(56, 189, 248) : Color.FromRgb(34, 197, 94)), 1.2),
                cone);

            dc.DrawEllipse(
                new SolidColorBrush(sel ? Color.FromRgb(56, 189, 248) : Color.FromRgb(14, 165, 233)),
                new Pen(Brushes.White, sel ? 2.5 : 1.5),
                new Point(px, py), 8, 8);
            DrawLabel(dc, pin.Label, px + 10, py - 7, Brushes.White, 11);
        }
    }

    private void DrawLabel(DrawingContext dc, string text, double x, double y, Brush brush, double size)
    {
        var ft = new FormattedText(text, System.Globalization.CultureInfo.CurrentCulture,
            FlowDirection.LeftToRight, new Typeface("Segoe UI"), size, brush,
            VisualTreeHelper.GetDpi(this).PixelsPerDip);
        dc.DrawText(ft, new Point(x, y));
    }
}
