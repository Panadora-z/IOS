using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using ThoCam.App.Controls;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;

namespace ThoCam.App.Views;

public partial class PlansView : UserControl
{
    private FloorPlan? _currentFloor;
    private bool _suppressSlider;

    public PlansView()
    {
        InitializeComponent();
        FloorCanvas.FloorChanged += OnCanvasMutated;
        FloorCanvas.SelectedPinChanged += OnSelectedPinChanged;
        App.Services.ActiveProjectChanged += () => Dispatcher.Invoke(LoadFloors);
        LoadFloors();
    }

    public void LoadFloors()
    {
        var proj = App.Services.ActiveProject;
        if (proj.Floors.Count == 0) proj.Floors.Add(new FloorPlan { Id = "f1", Name = "Tầng 1" });
        FloorCombo.ItemsSource = null;
        FloorCombo.ItemsSource = proj.Floors;
        FloorCombo.SelectedIndex = 0;
        BindSelectedFloor();
    }

    private void BindSelectedFloor()
    {
        _currentFloor = FloorCombo.SelectedItem as FloorPlan ?? App.Services.ActiveProject.Floors.First();
        PlanWBox.Text = _currentFloor.PlanWidthMeters.ToString("0.#");
        DropBox.Text = _currentFloor.CableDropMeters.ToString("0.#");
        FloorCanvas.Bind(_currentFloor, App.Services.ActiveProject.Pins);
        UpdateCableReadout();
    }

    private void UpdateCableReadout()
    {
        if (_currentFloor is null) return;
        var floorPins = App.Services.ActiveProject.Pins.Where(p => p.FloorId == _currentFloor.Id).ToList();
        double meters = PoeAndCableCalculator.EstimateFloorCableMeters(_currentFloor, floorPins);
        CableEstimateText.Text = $"Cam tầng này: {floorPins.Count} • Ước lượng cáp: {meters:F1} m";
    }

    private void OnCanvasMutated()
    {
        UpdateCableReadout();
        App.Services.SaveActiveProject();
    }

    private void OnFloorChanged(object sender, SelectionChangedEventArgs e)
    {
        if (FloorCombo.SelectedItem is FloorPlan) BindSelectedFloor();
    }

    private void OnAddFloorClick(object sender, RoutedEventArgs e)
    {
        var floors = App.Services.ActiveProject.Floors;
        int n = floors.Count + 1;
        var f = new FloorPlan { Id = $"f{n}_{Guid.NewGuid().ToString("N")[..4]}", Name = $"Tầng {n}" };
        floors.Add(f);
        App.Services.SaveActiveProject();
        LoadFloors();
        FloorCombo.SelectedItem = f;
    }

    private void OnImportImageClick(object sender, RoutedEventArgs e)
    {
        if (_currentFloor is null) return;
        var dlg = new OpenFileDialog { Filter = "Ảnh mặt bằng (*.png;*.jpg;*.jpeg;*.bmp)|*.png;*.jpg;*.jpeg;*.bmp" };
        if (dlg.ShowDialog() == true)
        {
            _currentFloor.ImagePath = dlg.FileName;
            App.Services.SaveActiveProject();
            FloorCanvas.Bind(_currentFloor, App.Services.ActiveProject.Pins);
        }
    }

    private void OnModeChanged(object sender, RoutedEventArgs e)
    {
        if (FloorCanvas is null) return;
        FloorCanvas.ToolMode = ModeAddCam.IsChecked == true ? FloorplanToolMode.AddCamera
            : ModeSketch.IsChecked == true ? FloorplanToolMode.SketchWall
            : ModeRecorder.IsChecked == true ? FloorplanToolMode.PlaceRecorder
            : FloorplanToolMode.SelectOrDrag;
    }

    private void OnApplyScaleClick(object sender, RoutedEventArgs e)
    {
        if (_currentFloor is null) return;
        if (double.TryParse(PlanWBox.Text, out var w) && w > 0) _currentFloor.PlanWidthMeters = w;
        if (double.TryParse(DropBox.Text, out var d) && d >= 0) _currentFloor.CableDropMeters = d;
        App.Services.SaveActiveProject();
        UpdateCableReadout();
        FloorCanvas.RefreshVisual();
    }

    private void OnClearSketchClick(object sender, RoutedEventArgs e)
    {
        if (_currentFloor is null) return;
        _currentFloor.Sketch.Clear();
        App.Services.SaveActiveProject();
        FloorCanvas.RefreshVisual();
    }

    private void OnSelectedPinChanged(CameraPin? pin)
    {
        _suppressSlider = true;
        if (pin is not null)
        {
            PinLabelBox.Text = pin.Label;
            AngleSlider.Value = pin.AngleDeg;
            FovSlider.Value = pin.FovDeg;
            RangeSlider.Value = pin.RangeMeters;
        }
        else
        {
            PinLabelBox.Text = "";
        }
        _suppressSlider = false;
    }

    private void OnPinSliderChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (_suppressSlider || FloorCanvas?.SelectedPin is null) return;
        FloorCanvas.SelectedPin.AngleDeg = AngleSlider.Value;
        FloorCanvas.SelectedPin.FovDeg = FovSlider.Value;
        FloorCanvas.SelectedPin.RangeMeters = RangeSlider.Value;
        FloorCanvas.RefreshVisual();
    }

    private void OnSavePinClick(object sender, RoutedEventArgs e)
    {
        if (FloorCanvas.SelectedPin is null) return;
        FloorCanvas.SelectedPin.Label = string.IsNullOrWhiteSpace(PinLabelBox.Text) ? "CAM" : PinLabelBox.Text.Trim();
        App.Services.SaveActiveProject();
        FloorCanvas.RefreshVisual();
    }

    private void OnDeletePinClick(object sender, RoutedEventArgs e)
    {
        if (FloorCanvas.SelectedPin is null) return;
        App.Services.ActiveProject.Pins.Remove(FloorCanvas.SelectedPin);
        App.Services.SaveActiveProject();
        BindSelectedFloor();
    }
}
