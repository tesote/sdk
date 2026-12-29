using System.Collections.Generic;
using Tesote.Sdk.Errors;

namespace Tesote.Sdk.Internal;

/// <summary>
/// Request parameters by their name in the API. Skips null entries so callers
/// don't have to gate every <c>Add</c> on a null check, and refuses one name with two values.
/// </summary>
internal sealed class Params
{
    /// <summary>Rows per page when neither limit nor per_page is given.</summary>
    private const int DefaultPerPage = 50;

    private readonly Dictionary<string, object> _values = new();

    public IReadOnlyDictionary<string, object> Values => _values;

    public Params Add(string key, object? value)
    {
        if (value is not null && !_values.TryAdd(key, value) && !_values[key].Equals(value))
        {
            throw new ConfigException($"{key} is given twice, with different values");
        }
        return this;
    }

    /// <summary>
    /// Adds limit and offset as the page and per_page the API reads. Throws when
    /// they do not name exactly one page.
    /// </summary>
    public Params AddPage(int? limit, int? offset, int maxPerPage)
    {
        if (limit is null && offset is null)
        {
            return this;
        }
        if (_values.ContainsKey("page") || _values.ContainsKey("per_page"))
        {
            throw new ConfigException("give page and perPage, or limit and offset, not both");
        }
        var size = limit ?? DefaultPerPage;
        var skip = offset ?? 0;
        if (size < 1 || size > maxPerPage)
        {
            throw new ConfigException($"limit must be from 1 to {maxPerPage}");
        }
        if (skip < 0 || skip % size != 0)
        {
            throw new ConfigException($"offset must be a multiple of limit ({size}): the API pages by page");
        }
        return Add("per_page", size).Add("page", (skip / size) + 1);
    }
}
