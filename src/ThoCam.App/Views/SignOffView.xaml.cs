using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;
using Microsoft.Win32;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Documents;

namespace ThoCam.App.Views;

public partial class SignOffView : UserControl
{
    private string? _lastQrPayload;

    public SignOffView()
    {
        InitializeComponent();
        BankCombo.ItemsSource = VietQrService.NapasBanks;
        BankCombo.SelectedIndex = 0;

        SigCanvasA.SignatureChanged += () => App.Services.SaveActiveProject();
        SigCanvasB.SignatureChanged += () => App.Services.SaveActiveProject();
        App.Services.ActiveProjectChanged += () => Dispatcher.Invoke(LoadFromProject);

        LoadFromProject();
    }

    public void LoadFromProject()
    {
        var p = App.Services.ActiveProject;
        QuoteGrid.ItemsSource = p.Quote.Lines.Where(l => !l.IsDeleted).ToList();
        DiscountBox.Text = p.Quote.DiscountPercent.ToString("0.#");
        VatCheck.IsChecked = p.Quote.VatEnabled;
        VatBox.Text = p.Quote.VatPercent.ToString("0.#");
        DepositBox.Text = p.Quote.DepositAmount.ToString("N0");

        var bank = VietQrService.NapasBanks.FirstOrDefault(b => b.Bin == p.Contractor.BankBin) ?? VietQrService.NapasBanks[0];
        BankCombo.SelectedItem = bank;
        BankAcctBox.Text = p.Contractor.BankAccountNumber;

        PartyACompanyBox.Text = string.IsNullOrEmpty(p.Acceptance.PartyA.Company) ? p.ClientName : p.Acceptance.PartyA.Company;
        PartyARepBox.Text = p.Acceptance.PartyA.Representative;
        InstallAddrBox.Text = p.Acceptance.PartyA.InstallAddress;
        AccountUserBox.Text = p.Acceptance.AccountUser;
        UserGuidedCheck.IsChecked = p.Acceptance.UserGuided;
        ChecklistGrid.ItemsSource = p.Acceptance.Items;

        SigCanvasA.Bind(p.Acceptance.CustomerSignature);
        SigCanvasB.Bind(p.Acceptance.TechnicianSignature);

        RenderTotalsAndQr();
    }

    private void RenderTotalsAndQr()
    {
        var p = App.Services.ActiveProject;
        var t = QuoteService.ComputeTotals(p.Quote);
        TotalsText.Text = $"Dòng vật tư: {t.ActiveLineCount}\nTạm tính: {t.Subtotal:N0} VND\nChiết khấu: -{t.DiscountTotal:N0} VND\nVAT: {t.VatAmount:N0} VND\nTỔNG CỘNG: {t.GrandTotal:N0} VND\nTiền cọc: {t.DepositAmount:N0} VND\nCòn lại: {t.BalanceDue:N0} VND";

        string bin = (BankCombo.SelectedItem as BankBinInfo)?.Bin ?? "970436";
        string acct = BankAcctBox.Text.Trim();
        if (string.IsNullOrEmpty(acct))
        {
            QrImage.Source = null;
            _lastQrPayload = null;
            QrStatusText.Text = "Nhập số tài khoản ngân hàng để tự tạo mã VietQR nhận cọc.";
            return;
        }

        try
        {
            decimal qrAmt = t.DepositAmount > 0 ? t.DepositAmount : t.GrandTotal;
            _lastQrPayload = VietQrService.BuildPayload(bin, acct, qrAmt > 0 ? qrAmt : null, $"COC {p.Name}");
            byte[] png = VietQrService.RenderQrPng(_lastQrPayload, pixelsPerModule: 6);
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.StreamSource = new MemoryStream(png);
            bmp.EndInit();
            bmp.Freeze();
            QrImage.Source = bmp;
            QrStatusText.Text = $"VietQR EMVCo hợp lệ (CRC-16 ✓) • {qrAmt:N0} VND";
        }
        catch (Exception ex)
        {
            QrImage.Source = null;
            _lastQrPayload = null;
            QrStatusText.Text = $"Lỗi VietQR: {ex.Message}";
        }
    }

    private void OnAddQuoteLineClick(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrWhiteSpace(LineNameBox.Text)) return;
        decimal qty = decimal.TryParse(LineQtyBox.Text, out var q) && q > 0 ? q : 1m;
        decimal price = QuoteService.ParseMoneyVnd(LinePriceBox.Text);
        App.Services.ActiveProject.Quote.Lines.Add(new QuoteLineItem
        {
            Name = LineNameBox.Text.Trim(),
            Quantity = qty,
            UnitPrice = price
        });
        LineNameBox.Clear();
        App.Services.SaveActiveProject();
    }

    private void OnApplyComboClick(object sender, RoutedEventArgs e)
    {
        var combos = App.Services.Repository.LoadCombos();
        if (combos.Count == 0) return;
        QuoteService.ApplyCombo(App.Services.ActiveProject.Quote, combos[0]);
        App.Services.SaveActiveProject();
    }

    private void OnDeleteQuoteLineClick(object sender, RoutedEventArgs e)
    {
        if (QuoteGrid.SelectedItem is not QuoteLineItem line) return;
        QuoteService.SoftDeleteLine(App.Services.ActiveProject.Quote, line.Id);
        App.Services.SaveActiveProject();
    }

    private void OnRecalcQuoteClick(object sender, RoutedEventArgs e)
    {
        var p = App.Services.ActiveProject;
        p.Quote.DiscountPercent = decimal.TryParse(DiscountBox.Text, out var d) ? Math.Clamp(d, 0, 100) : 0;
        p.Quote.DiscountCleared = p.Quote.DiscountPercent == 0;
        p.Quote.VatEnabled = VatCheck.IsChecked == true;
        p.Quote.VatPercent = decimal.TryParse(VatBox.Text, out var v) ? Math.Clamp(v, 0, 30) : 8;
        p.Quote.VatCleared = !p.Quote.VatEnabled;
        p.Quote.DepositAmount = QuoteService.ParseMoneyVnd(DepositBox.Text);
        p.Quote.DepositCleared = p.Quote.DepositAmount == 0;

        if (BankCombo.SelectedItem is BankBinInfo b) p.Contractor.BankBin = b.Bin;
        p.Contractor.BankAccountNumber = BankAcctBox.Text.Trim();

        App.Services.SaveActiveProject();
    }

    private void OnClearSigAClick(object sender, RoutedEventArgs e) => SigCanvasA.Clear();
    private void OnClearSigBClick(object sender, RoutedEventArgs e) => SigCanvasB.Clear();

    private void OnSaveAcceptanceClick(object sender, RoutedEventArgs e)
    {
        var p = App.Services.ActiveProject;
        p.Acceptance.PartyA.Company = PartyACompanyBox.Text.Trim();
        p.Acceptance.PartyA.Representative = PartyARepBox.Text.Trim();
        p.Acceptance.PartyA.InstallAddress = InstallAddrBox.Text.Trim();
        p.Acceptance.AccountUser = AccountUserBox.Text.Trim();
        p.Acceptance.UserGuided = UserGuidedCheck.IsChecked == true;
        p.Acceptance.Date ??= DateTime.Today;
        App.Services.SaveActiveProject();
        MessageBox.Show("Đã lưu biên bản nghiệm thu và chữ ký.", "Panadora");
    }

    private void OnExportAcceptancePdfClick(object sender, RoutedEventArgs e)
    {
        OnSaveAcceptanceClick(sender, e);
        var dlg = new SaveFileDialog { Filter = "PDF (*.pdf)|*.pdf", FileName = "BienBan.pdf" };
        if (dlg.ShowDialog() == true)
        {
            File.WriteAllBytes(dlg.FileName, PdfReportGenerator.GenerateAcceptancePdf(App.Services.ActiveProject));
            MessageBox.Show($"Đã xuất biên bản PDF thành công:\n{dlg.FileName}", "Panadora");
        }
    }

    private void OnExportQuotePdfClick(object sender, RoutedEventArgs e)
    {
        OnRecalcQuoteClick(sender, e);
        var dlg = new SaveFileDialog { Filter = "PDF (*.pdf)|*.pdf", FileName = "BaoGia_Panadora.pdf" };
        if (dlg.ShowDialog() == true)
        {
            File.WriteAllBytes(dlg.FileName, PdfReportGenerator.GenerateQuotePdf(App.Services.ActiveProject, _lastQrPayload));
            MessageBox.Show($"Đã xuất báo giá PDF thành công:\n{dlg.FileName}", "Panadora");
        }
    }

    private void OnExportXlsxClick(object sender, RoutedEventArgs e)
    {
        var dlg = new SaveFileDialog { Filter = "Excel (*.xlsx)|*.xlsx", FileName = "BaoGia_Panadora.xlsx" };
        if (dlg.ShowDialog() == true)
        {
            File.WriteAllBytes(dlg.FileName, SpreadsheetExportService.ExportQuoteXlsx(App.Services.ActiveProject));
            MessageBox.Show($"Đã xuất bảng tính Excel (.xlsx) thành công:\n{dlg.FileName}", "Panadora");
        }
    }
}
