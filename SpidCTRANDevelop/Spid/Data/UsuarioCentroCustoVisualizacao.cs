namespace Spid.Data;

public class UsuarioCentroCustoVisualizacao
{
    public int Id { get; set; }

    public int UsuarioId { get; set; }
    public Usuario Usuario { get; set; } = null!;

    public int CentroCustoId { get; set; }
    public CentroCusto CentroCusto { get; set; } = null!;

    public DateTime DataConcessao { get; set; } = DateTime.UtcNow;
}
