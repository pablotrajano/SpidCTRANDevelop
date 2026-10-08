namespace Spid.Data;

/// <summary>
/// Snapshot imutável do gestor titular de cada centro de custo no momento do encerramento mensal.
/// Garante que alterações posteriores de gestores não afetem retroativamente o histórico de meses encerrados.
/// </summary>
public class EncerramentoCentroCusto
{
    public int Id { get; set; }

    public int Ano { get; set; }
    public int Mes { get; set; }

    public int CentroCustoId { get; set; }
    public CentroCusto? CentroCusto { get; set; }

    public int? GestorTitularId { get; set; }
    public Usuario? GestorTitular { get; set; }

    public string GestorTitularNome { get; set; } = "";

    public DateTime DataGravacao { get; set; }
}
