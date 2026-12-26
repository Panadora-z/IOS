using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using ThoCam.Core.Models;

namespace ThoCam.App.Controls;

public sealed class SignatureCanvasControl : FrameworkElement
{
    private List<SignatureStroke> _strokes = [];
    private SignatureStroke? _activeStroke;

    public event Action? SignatureChanged;

    public SignatureCanvasControl()
    {
        ClipToBounds = true;
    }

    public void Bind(List<SignatureStroke> strokes)
    {
        _strokes = strokes;
        InvalidateVisual();
    }

    public void Clear()
    {
        _strokes.Clear();
        SignatureChanged?.Invoke();
        InvalidateVisual();
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        base.OnMouseLeftButtonDown(e);
        if (ActualWidth <= 0 || ActualHeight <= 0) return;
        var p = e.GetPosition(this);
        _activeStroke = new SignatureStroke
        {
            Points = [new Point2D(Math.Clamp(p.X / ActualWidth, 0, 1), Math.Clamp(p.Y / ActualHeight, 0, 1))]
        };
        _strokes.Add(_activeStroke);
        CaptureMouse();
        InvalidateVisual();
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (_activeStroke is null || e.LeftButton != MouseButtonState.Pressed || ActualWidth <= 0 || ActualHeight <= 0) return;
        var p = e.GetPosition(this);
        _activeStroke.Points.Add(new Point2D(Math.Clamp(p.X / ActualWidth, 0, 1), Math.Clamp(p.Y / ActualHeight, 0, 1)));
        InvalidateVisual();
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        base.OnMouseLeftButtonUp(e);
        if (_activeStroke is not null)
        {
            _activeStroke = null;
            SignatureChanged?.Invoke();
        }
        ReleaseMouseCapture();
    }

    protected override void OnRender(DrawingContext dc)
    {
        base.OnRender(dc);
        dc.DrawRoundedRectangle(Brushes.White, new Pen(new SolidColorBrush(Color.FromRgb(148, 163, 184)), 1),
            new Rect(0, 0, ActualWidth, ActualHeight), 6, 6);

        var pen = new Pen(new SolidColorBrush(Color.FromRgb(15, 23, 142)), 2.2)
        {
            StartLineCap = PenLineCap.Round,
            EndLineCap = PenLineCap.Round
        };

        foreach (var stroke in _strokes)
        {
            for (int i = 1; i < stroke.Points.Count; i++)
            {
                var a = stroke.Points[i - 1];
                var b = stroke.Points[i];
                dc.DrawLine(pen,
                    new Point(a.X * ActualWidth, a.Y * ActualHeight),
                    new Point(b.X * ActualWidth, b.Y * ActualHeight));
            }
        }
    }
}
