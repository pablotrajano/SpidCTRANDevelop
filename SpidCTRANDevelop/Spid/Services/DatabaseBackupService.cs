namespace Spid.Services;

using System;
using System.Data;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;

public class BackupDownloadResult
{
    public string FileName { get; set; } = string.Empty;
    public Stream Stream { get; set; } = Stream.Null;
    public long? ContentLength { get; set; }
}

public class CleanupStream : Stream
{
    private readonly Stream _innerStream;
    private readonly Func<ValueTask>? _onDisposeAsync;
    private readonly Action? _onDispose;
    private bool _disposed;

    public CleanupStream(Stream innerStream, Func<ValueTask>? onDisposeAsync = null, Action? onDispose = null)
    {
        _innerStream = innerStream;
        _onDisposeAsync = onDisposeAsync;
        _onDispose = onDispose;
    }

    public override bool CanRead => _innerStream.CanRead;
    public override bool CanSeek => _innerStream.CanSeek;
    public override bool CanWrite => _innerStream.CanWrite;
    public override long Length => _innerStream.Length;
    public override long Position
    {
        get => _innerStream.Position;
        set => _innerStream.Position = value;
    }

    public override void Flush() => _innerStream.Flush();
    public override Task FlushAsync(CancellationToken cancellationToken) => _innerStream.FlushAsync(cancellationToken);
    public override int Read(byte[] buffer, int offset, int count) => _innerStream.Read(buffer, offset, count);
    public override Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken) => _innerStream.ReadAsync(buffer, offset, count, cancellationToken);
    public override ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default) => _innerStream.ReadAsync(buffer, cancellationToken);
    public override long Seek(long offset, SeekOrigin origin) => _innerStream.Seek(offset, origin);
    public override void SetLength(long value) => _innerStream.SetLength(value);
    public override void Write(byte[] buffer, int offset, int count) => _innerStream.Write(buffer, offset, count);
    public override Task WriteAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken) => _innerStream.WriteAsync(buffer, offset, count, cancellationToken);
    public override ValueTask WriteAsync(ReadOnlyMemory<byte> buffer, CancellationToken cancellationToken = default) => _innerStream.WriteAsync(buffer, cancellationToken);

    protected override void Dispose(bool disposing)
    {
        if (!_disposed)
        {
            _disposed = true;
            if (disposing)
            {
                _innerStream.Dispose();
                _onDispose?.Invoke();
            }
        }
        base.Dispose(disposing);
    }

    public override async ValueTask DisposeAsync()
    {
        if (!_disposed)
        {
            _disposed = true;
            await _innerStream.DisposeAsync();
            if (_onDisposeAsync != null)
            {
                await _onDisposeAsync.Invoke();
            }
            else
            {
                _onDispose?.Invoke();
            }
        }
        await base.DisposeAsync();
    }
}

public class DatabaseBackupService
{
    private readonly IConfiguration _configuration;
    private readonly ILogger<DatabaseBackupService> _logger;

    public DatabaseBackupService(IConfiguration configuration, ILogger<DatabaseBackupService> logger)
    {
        _configuration = configuration;
        _logger = logger;
    }

    public async Task<BackupDownloadResult> GerarBackupStreamAsync(CancellationToken cancellationToken = default)
    {
        var connectionString = Environment.GetEnvironmentVariable("SPID_CONNECTION_STRING")
            ?? _configuration.GetConnectionString("DefaultConnection")
            ?? throw new InvalidOperationException("A connection string 'DefaultConnection' não foi configurada.");

        var connection = new SqlConnection(connectionString);
        await connection.OpenAsync(cancellationToken);

        string? fullPath = null;
        string? fileName = null;

        try
        {
            // 1. Obter nome do banco de dados atual
            var dbName = connection.Database;
            if (string.IsNullOrWhiteSpace(dbName))
            {
                using var getDbCmd = new SqlCommand("SELECT DB_NAME();", connection);
                dbName = (string?)await getDbCmd.ExecuteScalarAsync(cancellationToken) ?? "Spid";
            }

            // 2. Determinar pasta onde o SQL Server pode gravar o backup
            var customFolder = _configuration["DatabaseBackup:BackupFolder"]
                ?? Environment.GetEnvironmentVariable("SPID_BACKUP_FOLDER");

            string backupDir;
            if (!string.IsNullOrWhiteSpace(customFolder))
            {
                backupDir = customFolder.Trim();
            }
            else
            {
                var queryDir = @"
DECLARE @BackupDir NVARCHAR(512) = CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS NVARCHAR(512));
IF @BackupDir IS NULL OR @BackupDir = ''
    SET @BackupDir = CAST(SERVERPROPERTY('InstanceDefaultDataPath') AS NVARCHAR(512));
IF @BackupDir IS NULL OR @BackupDir = ''
    SELECT TOP 1 @BackupDir = LEFT(physical_name, LEN(physical_name) - CHARINDEX(CASE WHEN physical_name LIKE '%/%' THEN '/' ELSE '\' END, REVERSE(physical_name)))
    FROM sys.database_files WHERE type_desc = 'ROWS';

SELECT @BackupDir;
";
                using var getDirCmd = new SqlCommand(queryDir, connection);
                backupDir = (string?)await getDirCmd.ExecuteScalarAsync(cancellationToken) ?? "/var/opt/mssql/data";
            }

            char sep = backupDir.Contains('/') ? '/' : '\\';
            if (!backupDir.EndsWith('/') && !backupDir.EndsWith('\\'))
            {
                backupDir += sep;
            }

            var agora = DateTime.Now;
            // Nome padronizado entregue ao navegador no download: Spid_dd_MM_yyyy.bak
            fileName = $"{dbName}_{agora:dd_MM_yyyy}.bak";
            // Nome temporário único no disco do SQL Server para evitar conflito em downloads simultâneos no mesmo dia
            var tempFileName = $"{dbName}_{agora:dd_MM_yyyy_HHmmss}_{Guid.NewGuid().ToString("N")[..6]}.bak";
            fullPath = backupDir + tempFileName;

            _logger.LogInformation("Gerando backup do banco [{DbName}] em: {FullPath}", dbName, fullPath);

            // 3. Executar o BACKUP DATABASE no SQL Server
            // COPY_ONLY garante que rotinas de backups agendadas (diferenciais/transacionais) em produção não sejam impactadas
            var escapedDbName = dbName.Replace("]", "]]");
            var backupSql = $@"
BACKUP DATABASE [{escapedDbName}]
TO DISK = @fullPath
WITH FORMAT, INIT, COPY_ONLY, STATS = 10;
";
            using (var backupCmd = new SqlCommand(backupSql, connection))
            {
                backupCmd.CommandTimeout = 300; // 5 minutos
                backupCmd.Parameters.Add(new SqlParameter("@fullPath", SqlDbType.NVarChar, 512) { Value = fullPath });
                await backupCmd.ExecuteNonQueryAsync(cancellationToken);
            }

            _logger.LogInformation("Backup gerado com sucesso em {FullPath}", fullPath);

            // 4. Cenário A: O arquivo gerado está no sistema de arquivos local da aplicação web (ex: Windows IIS com SQL Server local)
            if (File.Exists(fullPath))
            {
                try
                {
                    var fileInfo = new FileInfo(fullPath);
                    var fileStream = new FileStream(fullPath, FileMode.Open, FileAccess.Read, FileShare.Read, 64 * 1024, FileOptions.Asynchronous);

                    // Fechar conexão com o banco pois o streaming é do disco local
                    await connection.DisposeAsync();

                    var trackedStream = new CleanupStream(fileStream, onDispose: () =>
                    {
                        try
                        {
                            if (File.Exists(fullPath))
                            {
                                File.Delete(fullPath);
                                _logger.LogInformation("Arquivo de backup temporário excluído com sucesso do disco: {FullPath}", fullPath);
                            }
                        }
                        catch (Exception ex)
                        {
                            _logger.LogWarning(ex, "Aviso ao excluir arquivo de backup temporário {FullPath}", fullPath);
                        }
                    });

                    return new BackupDownloadResult
                    {
                        FileName = fileName,
                        Stream = trackedStream,
                        ContentLength = fileInfo.Length
                    };
                }
                catch (Exception ex)
                {
                    _logger.LogWarning(ex, "Arquivo existe em {FullPath}, mas não pôde ser aberto diretamente pelo processo web. Tentando via OPENROWSET...", fullPath);
                }
            }

            // 5. Cenário B: SQL Server está em outro container/host (ex: Docker no Mac ou servidor remoto)
            // Lemos o blob do arquivo via OPENROWSET(BULK ..., SINGLE_BLOB) com streaming assíncrono
            _logger.LogInformation("Abrindo stream do backup via OPENROWSET para {FullPath}", fullPath);

            var readCmd = new SqlCommand(
                $"SELECT BulkColumn FROM OPENROWSET(BULK N'{fullPath.Replace("'", "''")}', SINGLE_BLOB) AS x;",
                connection
            );
            readCmd.CommandTimeout = 300;

            var reader = await readCmd.ExecuteReaderAsync(CommandBehavior.SequentialAccess, cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                reader.Dispose();
                readCmd.Dispose();
                throw new InvalidOperationException("Não foi possível ler os dados do backup gerado.");
            }

            var blobStream = reader.GetStream(0);

            var cleanupStream = new CleanupStream(blobStream, onDisposeAsync: async () =>
            {
                try
                {
                    reader.Dispose();
                    readCmd.Dispose();

                    // Tentar excluir arquivo temporário no SQL Server via xp_delete_file
                    using var deleteCmd = new SqlCommand("EXEC master.dbo.xp_delete_file 0, @path;", connection);
                    deleteCmd.Parameters.Add(new SqlParameter("@path", SqlDbType.NVarChar, 512) { Value = fullPath });
                    deleteCmd.CommandTimeout = 30;
                    await deleteCmd.ExecuteNonQueryAsync();
                    _logger.LogInformation("Arquivo temporário excluído no SQL Server via xp_delete_file: {FullPath}", fullPath);
                }
                catch (Exception ex)
                {
                    _logger.LogWarning(ex, "Aviso ao excluir backup temporário no SQL Server: {FullPath}", fullPath);
                }
                finally
                {
                    await connection.DisposeAsync();
                }
            });

            return new BackupDownloadResult
            {
                FileName = fileName,
                Stream = cleanupStream
            };
        }
        catch
        {
            if (connection.State == ConnectionState.Open)
            {
                try
                {
                    if (!string.IsNullOrEmpty(fullPath))
                    {
                        if (File.Exists(fullPath))
                        {
                            File.Delete(fullPath);
                        }
                        else
                        {
                            using var deleteCmd = new SqlCommand("EXEC master.dbo.xp_delete_file 0, @path;", connection);
                            deleteCmd.Parameters.Add(new SqlParameter("@path", SqlDbType.NVarChar, 512) { Value = fullPath });
                            deleteCmd.CommandTimeout = 15;
                            await deleteCmd.ExecuteNonQueryAsync();
                        }
                    }
                }
                catch { }
                await connection.DisposeAsync();
            }
            throw;
        }
    }
}
