// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title JOY
/// @notice Token ERC-20 con símbolo JOY y 18 decimales
/// @dev adress correcta  puede crear tokens
contract JoyfeToken is ERC20, Ownable {
    /// @notice adress autorizada para mintear
    address public minter;

    /// @notice Se emite al cambiar la dirección autorizada
    /// @param anterior adress que podía mintear hasta ahora
    /// @param nuevo adress que puede mintear desde ahora
    event MinterActualizado(address indexed anterior, address indexed nuevo);

    /// @notice Si no tiene permisos para mintear
    /// @param cuenta address rechazada
    error NoAutorizado(address cuenta);

    /// @notice Si direccion indicada esta vacia 
    error DireccionErronea();

    /// @dev Revierte si quien llama no es el minter
    modifier onlyMinter() {
        if (msg.sender != minter) revert NoAutorizado(msg.sender);
        _;
    }

    /// @notice Crea token nombra owner al que lo despliega
    constructor() ERC20("Joyfe Token", "JOY") Ownable(msg.sender) {}

    /// @notice Cambia la dirección que puede mintear
    /// @dev Solo puede llamarla el owner
    /// @param nuevo address que podrá mintear desde ahora
    
    function setMinter(address nuevo) external onlyOwner {
        if (nuevo == address(0)) {
            revert DireccionErronea();
        }
        emit MinterActualizado(minter, nuevo);
        minter = nuevo;
    }

    /// @notice Crear JOY
    /// @dev Solo puede llamarla el minter
    /// @param to adress que recibe tokens
    /// @param amount cantidad son 18 decimales
    function mint(address to, uint256 amount) external onlyMinter {
        _mint(to, amount);
    }
}
