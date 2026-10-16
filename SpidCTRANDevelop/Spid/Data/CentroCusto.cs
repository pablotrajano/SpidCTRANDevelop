namespace Spid.Data;

public class CentroCusto
{
    public int Id { get; set; }
    public string Nome { get; set; } = null!; // ex.: "CTRAN/SEMOV"

    public int? GestorTitularId { get; set; }
    public Usuario? GestorTitular { get; set; }

    public ICollection<Colaborador> Colaboradores { get; set; } = new List<Colaborador>();
    public ICollection<Viagem> Viagens { get; set; } = new List<Viagem>();
    public ICollection<Usuario> Usuarios { get; set; } = new List<Usuario>();
    public ICollection<UsuarioCentroCustoVisualizacao> UsuariosVisualizacao { get; set; } = new List<UsuarioCentroCustoVisualizacao>();
}
