using ThoCam.Core.Models;
using ThoCam.Core.Services.Documents;

namespace ThoCam.Mobile.Pages;

public sealed class SignOffPage : ContentPage
{
    private readonly Entry _lineName = new() { Placeholder = "Tên vật tư / hạng mục" };
    private readonly Entry _lineQty = new() { Placeholder = "Số lượng", Text = "1", Keyboard = Keyboard.Numeric };
    private readonly Entry _linePrice = new() { Placeholder = "Đơn giá (VND)", Text = "950000", Keyboard = Keyboard.Numeric };
    private readonly Picker _bankPicker = new() { Title = "Ngân hàng NAPAS" };
    private readonly Entry _acctEntry = new() { Placeholder = "Số tài khoản VietQR" };
    private readonly Label _totalsLabel = new() { TextColor = Color.FromArgb("#e2e8f0"), FontSize = 14 };
    private readonly Image _qrImage = new() { HeightRequest = 220, WidthRequest = 220, HorizontalOptions = LayoutOptions.Center };

    public SignOffPage()
    {
        Title = "Báo giá & VietQR";
        BackgroundColor = Color.FromArgb("#0b1424");

        _bankPicker.ItemsSource = VietQrService.NapasBanks.ToList();
        _bankPicker.SelectedIndex = 0;

        var addBtn = new Button { Text = "+ Thêm dòng báo giá", BackgroundColor = Color.FromArgb("#0ea5e9"), TextColor = Colors.Black };
        addBtn.Clicked += (_, _) =>
        {
            if (string.IsNullOrWhiteSpace(_lineName.Text)) return;
            decimal qty = decimal.TryParse(_lineQty.Text, out var q) && q > 0 ? q : 1m;
            decimal price = QuoteService.ParseMoneyVnd(_linePrice.Text ?? "");
            App.Services.ActiveProject.Quote.Lines.Add(new QuoteLineItem { Name = _lineName.Text.Trim(), Quantity = qty, UnitPrice = price });
            _lineName.Text = "";
            App.Services.SaveActiveProject();
            RefreshQuote();
        };

        var qrBtn = new Button { Text = "Cập nhật VietQR" };
        qrBtn.Clicked += (_, _) =>
        {
            var p = App.Services.ActiveProject;
            if (_bankPicker.SelectedItem is BankBinInfo b) p.Contractor.BankBin = b.Bin;
            p.Contractor.BankAccountNumber = (_acctEntry.Text ?? "").Trim();
            App.Services.SaveActiveProject();
            RefreshQuote();
        };

        var pdfBtn = new Button { Text = "Xuất & Chia sẻ PDF Báo giá" };
        pdfBtn.Clicked += async (_, _) =>
        {
            var p = App.Services.ActiveProject;
            byte[] pdf = PdfReportGenerator.GenerateQuotePdf(p);
            string path = Path.Combine(FileSystem.CacheDirectory, "BaoGia_Panadora.pdf");
            await File.WriteAllBytesAsync(path, pdf);
            await Share.Default.RequestAsync(new ShareFileRequest { Title = "Báo giá Panadora", File = new ShareFile(path) });
        };

        var xlsxBtn = new Button { Text = "Xuất & Chia sẻ Excel (.xlsx)" };
        xlsxBtn.Clicked += async (_, _) =>
        {
            byte[] xlsx = SpreadsheetExportService.ExportQuoteXlsx(App.Services.ActiveProject);
            string path = Path.Combine(FileSystem.CacheDirectory, "BaoGia_Panadora.xlsx");
            await File.WriteAllBytesAsync(path, xlsx);
            await Share.Default.RequestAsync(new ShareFileRequest { Title = "Báo giá Excel Panadora", File = new ShareFile(path) });
        };

        Content = new ScrollView
        {
            Content = new VerticalStackLayout
            {
                Padding = 16,
                Spacing = 10,
                Children =
                {
                    new Label { Text = "Báo giá & Mã VietQR nhận cọc", FontSize = 17, FontAttributes = FontAttributes.Bold, TextColor = Color.FromArgb("#38bdf8") },
                    _lineName, _lineQty, _linePrice, addBtn,
                    _totalsLabel,
                    _bankPicker, _acctEntry, qrBtn, _qrImage,
                    pdfBtn, xlsxBtn
                }
            }
        };
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        RefreshQuote();
    }

    private void RefreshQuote()
    {
        var p = App.Services.ActiveProject;
        var t = QuoteService.ComputeTotals(p.Quote);
        _totalsLabel.Text = $"Số dòng: {t.ActiveLineCount} | Tạm tính: {t.Subtotal:N0} VND\nTỔNG CỘNG: {t.GrandTotal:N0} VND | Cọc: {t.DepositAmount:N0} VND";
        _acctEntry.Text = p.Contractor.BankAccountNumber;

        if (!string.IsNullOrWhiteSpace(p.Contractor.BankAccountNumber))
        {
            try
            {
                decimal amt = t.DepositAmount > 0 ? t.DepositAmount : t.GrandTotal;
                string payload = VietQrService.BuildPayload(p.Contractor.BankBin, p.Contractor.BankAccountNumber, amt > 0 ? amt : null, $"COC {p.Name}");
                byte[] png = VietQrService.RenderQrPng(payload, 6);
                _qrImage.Source = ImageSource.FromStream(() => new MemoryStream(png));
            }
            catch { _qrImage.Source = null; }
        }
        else
        {
            _qrImage.Source = null;
        }
    }
}
