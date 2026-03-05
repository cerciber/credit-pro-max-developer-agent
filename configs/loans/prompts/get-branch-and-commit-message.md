Dame el nombre de la rama y un commit message corto que refleje el cambio realizado.
Solo 1 opción, la que consideres mas conveniente.
Y dame la respuesta como un JSON con el siguiente formato

```json
{
  "branch": "nombre-de-la-rama",
  "commit_message": "type(scope): Mensaje del commit"
}
```

Ejemplo:
```json
{
  "branch": "feature/add-user-authentication",
  "commit_message": "feat(auth): Agregar autenticación de usuarios con JWT"
}
```

Los tipos (type) comunes son: feat, fix, docs, style, refactor, test, chore, perf, ci, build.
Formato obligatorio:
tipo(scope opcional): descripción en minúsculas
La descripción debe ser corta, clara y en presente
NO termina con punto
NO usar mayúscula al inicio después de los dos puntos
No digas nada más, solo quiero la respuesta.
