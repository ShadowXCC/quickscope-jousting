using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Qsj.Service.Data.Migrations
{
    /// <inheritdoc />
    public partial class Grand : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "Placing",
                table: "MatchPlayers",
                type: "int",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "Placing",
                table: "MatchPlayers");
        }
    }
}
