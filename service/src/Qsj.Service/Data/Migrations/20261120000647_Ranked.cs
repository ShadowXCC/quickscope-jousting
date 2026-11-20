using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Qsj.Service.Data.Migrations
{
    /// <inheritdoc />
    public partial class Ranked : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "GamesBefore",
                table: "MatchPlayers",
                type: "int",
                nullable: true);

            migrationBuilder.AddColumn<double>(
                name: "MuAfter",
                table: "MatchPlayers",
                type: "float",
                nullable: true);

            migrationBuilder.AddColumn<double>(
                name: "MuBefore",
                table: "MatchPlayers",
                type: "float",
                nullable: true);

            migrationBuilder.AddColumn<double>(
                name: "SigmaAfter",
                table: "MatchPlayers",
                type: "float",
                nullable: true);

            migrationBuilder.AddColumn<double>(
                name: "SigmaBefore",
                table: "MatchPlayers",
                type: "float",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "FirstLeg",
                table: "Matches",
                type: "varchar(24)",
                unicode: false,
                maxLength: 24,
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "Leg",
                table: "Matches",
                type: "int",
                nullable: false,
                // Every match before M26 was its server's first and only one.
                defaultValue: 1);

            migrationBuilder.AddColumn<int>(
                name: "Wins",
                table: "Matches",
                type: "int",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.CreateTable(
                name: "Ratings",
                columns: table => new
                {
                    SteamId = table.Column<string>(type: "varchar(20)", unicode: false, maxLength: 20, nullable: false),
                    Ladder = table.Column<string>(type: "varchar(16)", unicode: false, maxLength: 16, nullable: false),
                    Mu = table.Column<double>(type: "float", nullable: false),
                    Sigma = table.Column<double>(type: "float", nullable: false),
                    Games = table.Column<int>(type: "int", nullable: false),
                    Wins = table.Column<int>(type: "int", nullable: false),
                    Losses = table.Column<int>(type: "int", nullable: false),
                    LastPlayed = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: true),
                    RowVersion = table.Column<byte[]>(type: "rowversion", rowVersion: true, nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Ratings", x => new { x.SteamId, x.Ladder });
                });

            migrationBuilder.CreateIndex(
                name: "IX_Ratings_Ladder_Games",
                table: "Ratings",
                columns: new[] { "Ladder", "Games" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "Ratings");

            migrationBuilder.DropColumn(
                name: "GamesBefore",
                table: "MatchPlayers");

            migrationBuilder.DropColumn(
                name: "MuAfter",
                table: "MatchPlayers");

            migrationBuilder.DropColumn(
                name: "MuBefore",
                table: "MatchPlayers");

            migrationBuilder.DropColumn(
                name: "SigmaAfter",
                table: "MatchPlayers");

            migrationBuilder.DropColumn(
                name: "SigmaBefore",
                table: "MatchPlayers");

            migrationBuilder.DropColumn(
                name: "FirstLeg",
                table: "Matches");

            migrationBuilder.DropColumn(
                name: "Leg",
                table: "Matches");

            migrationBuilder.DropColumn(
                name: "Wins",
                table: "Matches");
        }
    }
}
