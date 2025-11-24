# Tema 2 - ASC

## Merkel Root

Pentru construirea radacinii Merkle, am folosit doua kerneluri CUDA:

1. `hash_kernel` — calculează hash-ul pentru fiecare tranzactie de start
2. `merge_kernel` — concatenează hash-urile pentru a obtine hash-urile parinte

Codul scris pe CPU mergea iterativ, pe fiecare nivel extrage un hash, incrementeaza aplica functia de sha256, apoi trece la urmatorul nivel. Pe codul de CUDA, am extras doua cate doua hash-uri si le-am concatenat. Principul de concatenare este acelasi.

```text
Level 0 (initial):   [H0] [H1] [H2] [H3] [H4] [H5] [H6] [H7]
                      ↓↓   ↓↓   ↓↓   ↓↓
Level 1:            [H01] [H23] [H45] [H67]
                     ↓↓    ↓↓
Level 2:            [H0123] [H4567]
                      ↓↓
Level 3 (root):     [H01234567]
```

## Find Nonce

Pentru a gasi nonce-ul, initial am folosit varianta de unified memory (prin `cudaMallocManaged`) pentu a optimiza transferul de date intre CPU si GPU de a completa calculele din bloc dupa ce a fost gasit nonce-ul. Insa, aceasta varianta a adus un overhead destul de mare, in urmatoarea varianta am incercat sa ma folosesc de shared memory pentru a partaja datele, precum diffculty, care sunt constate pentru toate blocurile. In final, am revenit la varianta intiala in care am folosit `cudaMalloc`.

Varianta de cod CPU mergea iterativ. Pentru codul de CUDA am ales sa merg pe batch-uri. Am impartit INT32_MAX in batch-uri, iar fiecare thread verifica un nonce dintr-un batch. Batch-urile sunt verificate secvential, iar kernel-urile dintr-un thread acopera un interval de nonce-uri. Daca daca gaseste nonce-ul, se opreste si urmatoarele thread-uri nu mai sunt lansate. Deoacere mai multe thread-uri cauta nonce-ul, am folosit `atomicMin` pentru a salva cel mai mic nonce gasit.

## Rezultate

- Testul 1
```
1,900494,000000881511cfcd2e9374d7211f297af88db569e5dc26d7fdd2c949261518a6,0.00129,0.01123,0.01252
2,766620,000008a702026948c36b7a10f9ca5f17544a76d82640c15c0025f0e9ee1ab9c9,0.00134,0.00970,0.01104
3,1891498,00000ea442556e12d109108b2fb12b171846d8e4300b3e75d8cc6123a3ba60d9,0.00116,0.02265,0.02381
4,406593,00000f27c4382a2bad0b52cd26361676a6d639546854ea2f6d0e351cd34adbf7,0.00105,0.00574,0.00679
0.00484,0.04931,0.05415
```

- Testul 2
```
1,943459,0000090f0cb0b2282c1521c1ebfaed03f0abc78e0aa03ef74e87d3fd390991b4,0.00146,0.01186,0.01332
2,37276,00000814f1715786664b7f98c1bc94c45d43af0bff430df688fdd33f5b09df2d,0.00133,0.00138,0.00270
3,58778,00000136de6f150524d4c7d8bed6ea0ea25eb61e2838c8894af6085608f6b432,0.00130,0.00166,0.00296
4,697738,0000045e12b511a18da3920a322384bfba7384c4ec80b6b367e24c8d3b629c19,0.00129,0.00917,0.01045
5,1511194,00000ee66ed61e7cf1a3b3357475c1babbebdda1c85b5dd85ef3a1efdac688d3,0.00133,0.01832,0.01965
6,521935,0000084498d1ef9dd4bb4ff0a62c67ba76ceb5ff584818d636deb1bf2671fd26,0.00120,0.00702,0.00822
0.00790,0.04940,0.05730
```

- Testul 3
```
1,306595740,0000000cb437cda3f91a90f9caa0f96de49cad72d92b4f0e01d501b4ea681294,0.00260,3.35143,3.35403
2,77457731,000000024044f69da03bcf87ed827b9f049ebda6a68f94da985d8726467acc6d,0.00219,0.83926,0.84145
3,266092792,00000002dbf55154df8f53bf941c4c04ec2226eedb97c6657481d0fc664cdad9,0.00214,2.89994,2.90209
4,327939689,00000000a7bd8d319bd9b9fa5791f7297b9b0191d5a3fff036268ae0f7fc53fe,0.00216,3.57631,3.57847
5,282875934,00000006036a6362ed3afff569ebc0b4f737f1f6ef0741dcf6edfebac15eacef,0.00216,3.08487,3.08703
6,169857780,00000000d40ad63567eaf46eefa290e7e9f328d7ca9a8d150ad400735932aebd,0.00215,1.84754,1.84968
7,349485382,0000000446d63eb17f3d217517ac4b66d97c5badbb92cc79e73705d97a80d087,0.00215,3.80928,3.81142
8,673944999,00000004f5a39c3cb1dc89db4bf833cbdde133b98a5a9181163ccd99a4cf6139,0.00215,7.35551,7.35767
9,202339361,00000008d33fe69965ec28cd287f59dc5f21edaab5ac4aa4da1fdd93faa39ba3,0.00218,2.20419,2.20637
10,17513515,000000085e521cce31c767126f20d5fb97de65492cb91d15804ba0f25452984b,0.00236,0.19036,0.19272
11,274745582,0000000eca6d21b35eba0c4f50817ef16cd44a5b4e5a78d999cf94b2c2f2719a,0.00216,2.99444,2.99660
0.02439,32.15315,32.17754
```

- Testul 4
```
1,33865,0000517db16db1b0a4b3c2a1eee14ebc3c6beaae6420dc90a0643d23a03c167a,0.00448,0.00137,0.00585
2,4050,00007ddf6566d4687489b21cd2764bd286e6958dd7d365fbe30de7ca4b9bbb50,0.00440,0.00114,0.00554
3,166127,00002663dafd560b4a42eca2fba9ee2c4692318b271a40e087af715c238d879d,0.00425,0.00281,0.00706
4,8760,0000e977ded8d6d67b8a1c6f5954ee39e5f3099803292aabb6dcdc430d42fbdd,0.00422,0.00095,0.00517
5,7978,0000a8716c466d3ab64fefc62bf2b2e39b177db96546b167d4286c8032270b21,0.00421,0.00100,0.00521
6,30196,00003268d521dc0db0603eb1b4de4d9d910fbe4095a304e4692c96899390e836,0.00423,0.00127,0.00550
7,27032,0000bb180cf54a449b7999a19e5d0bd060188e38f2359eb85facf55f37b1a7fa,0.00422,0.00098,0.00521
8,26554,0000325792f0b9d31e8fa97ee03ce1977cd83b7ce51c219946db371284712f77,0.00423,0.00106,0.00528
9,151612,0000b07e02c96d65174edcad724c8ca12d4a1186efe59fb3d2bb5ee93470178b,0.00422,0.00269,0.00692
10,158592,0000f5e98829b6fc7d24b890e621b5ca64a6c7c4e4d097a126eae066b54b8de0,0.00419,0.00269,0.00689
0.04266,0.01596,0.05862
```

## Resurse
- [An Example of Parallel Merkle Tree Traversal: Post-Quantum Leighton-Micali Signature on the GPU](https://dl.acm.org/doi/10.1145/3659209)