using System.Security.Cryptography;

namespace LUMAR_ERP_API_V2.Utilities;

public sealed class CustomerIdentityGenerator
{
    public const string UppercaseLetters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    public const string Digits = "0123456789";

    public Guid GenerateGlobalCustomerUid() => Guid.CreateVersion7();

    public string GenerateCustomerCode()
    {
        Span<char> code = stackalloc char[13];
        code[0] = 'C';
        code[1] = '-';
        code[2] = UppercaseLetters[RandomNumberGenerator.GetInt32(UppercaseLetters.Length)];
        for (var index = 3; index <= 6; index++)
            code[index] = Digits[RandomNumberGenerator.GetInt32(Digits.Length)];
        code[7] = '-';
        code[8] = UppercaseLetters[RandomNumberGenerator.GetInt32(UppercaseLetters.Length)];
        for (var index = 9; index <= 12; index++)
            code[index] = Digits[RandomNumberGenerator.GetInt32(Digits.Length)];
        return new string(code);
    }

    public bool ValidateNewCustomerCode(string? code)
    {
        if (code is null || code.Length != 13 || code[0] != 'C' || code[1] != '-' || code[7] != '-')
            return false;
        if (!UppercaseLetters.Contains(code[2]) || !UppercaseLetters.Contains(code[8]))
            return false;
        for (var index = 3; index <= 6; index++)
            if (!Digits.Contains(code[index])) return false;
        for (var index = 9; index <= 12; index++)
            if (!Digits.Contains(code[index])) return false;
        return true;
    }
}