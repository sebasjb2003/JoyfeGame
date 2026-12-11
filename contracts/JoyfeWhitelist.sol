// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title Registro de direcciones permitidas y baneadas
/// @notice Decide qué direcciones pueden jugar a JoyfeGame
/// @dev Lo modifican el owner y el contrato JoyfeGame
contract JoyfeWhitelist is Ownable {
    /// @notice Estados posibles de una dirección
    enum Estado { SinRegistrar, Permitida, Baneada }

    /// @notice Dirección del contrato JoyfeGame
    address public game;

    /// @dev Estado de cada dirección
    mapping(address => Estado) private estados;

    /// @notice Se emite al cambiar la dirección de JoyfeGame
    /// @param anterior Dirección que tenía hasta ahora
    /// @param nuevo Dirección que tiene desde ahora
    event GameActualizado(address indexed anterior, address indexed nuevo);

    /// @notice Se emite al cambiar el estado de una dirección
    /// @param cuenta Dirección afectada
    /// @param estado Estado nuevo
    event EstadoCambiado(address indexed cuenta, Estado estado);

    /// @notice Quien llama no es el owner ni JoyfeGame
    /// @param cuenta Dirección rechazada
    error NoAutorizado(address cuenta);

    /// @notice La dirección indicada es la dirección vacía
    error DireccionErronea();

    /// @notice No se puede permitir una dirección baneada
    /// @param cuenta Dirección baneada
    error CuentaBaneada(address cuenta);

    /// @notice No se puede desbanear una dirección que no está baneada
    /// @param cuenta Dirección indicada
    error CuentaNoBaneada(address cuenta);

    /// @dev Revierte si quien llama no es el owner ni JoyfeGame
    modifier onlyOwnerOrGame() {
        if (msg.sender != owner() && msg.sender != game) {
            revert NoAutorizado(msg.sender);
        }
        _;
    }

    /// @notice Crea el registro y nombra owner a quien lo despliega
    constructor() Ownable(msg.sender) {}

    /// @notice Indica qué contrato es JoyfeGame
    /// @param nuevo Dirección del contrato JoyfeGame
    function setGame(address nuevo) external onlyOwner {
        if (nuevo == address(0)) revert DireccionErronea();
        emit GameActualizado(game, nuevo);
        game = nuevo;
    }

    /// @notice Permite jugar a una dirección
    /// @param cuenta Dirección que se va a permitir
    function permitir(address cuenta) external onlyOwnerOrGame {
        if (estados[cuenta] == Estado.Baneada) revert CuentaBaneada(cuenta);
        estados[cuenta] = Estado.Permitida;
        emit EstadoCambiado(cuenta, Estado.Permitida);
    }

    /// @notice Banea a una dirección
    /// @param cuenta Dirección que se va a banear
    function banear(address cuenta) external onlyOwnerOrGame {
        estados[cuenta] = Estado.Baneada;
        emit EstadoCambiado(cuenta, Estado.Baneada);
    }

    /// @notice Quita el baneo; después hay que volver a permitirla
    /// @param cuenta Dirección que se va a desbanear
    function desbanear(address cuenta) external onlyOwner {
        if (estados[cuenta] != Estado.Baneada) revert CuentaNoBaneada(cuenta);
        estados[cuenta] = Estado.SinRegistrar;
        emit EstadoCambiado(cuenta, Estado.SinRegistrar);
    }

    /// @notice Indica si una dirección puede jugar
    /// @param cuenta Dirección que se consulta
    /// @return true si está permitida
    function isAllowed(address cuenta) external view returns (bool) {
        return estados[cuenta] == Estado.Permitida;
    }

    /// @notice Indica si una dirección está baneada
    /// @param cuenta Dirección que se consulta
    /// @return true si está baneada
    function isBanned(address cuenta) external view returns (bool) {
        return estados[cuenta] == Estado.Baneada;
    }
}
